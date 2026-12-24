import AVFoundation
import Foundation

/// The links to the songs: the current one, the ones on screen, and second ways.
extension Player {
    // MARK: Resolving

    /// A cached link for `videoID` that is far from expiring, younger than 30 minutes and from this
    /// network, or nil (a stale one is dropped).
    private func cachedLink(_ videoID: String, network: String?) -> ResolvedStream? {
        guard let cached = streamCache[videoID] else { return nil }
        if let network, let origin = linkOrigin[videoID], origin.network != network {
            streamCache[videoID] = nil
            metrics.recordQueueEvent("Cached link for \(videoID) not used: network changed (\(origin.network) -> \(network))")
            return nil
        }
        if let origin = linkOrigin[videoID], Date().timeIntervalSince(origin.at) > QueueValues.Engine.maxLinkAge {
            streamCache[videoID] = nil
            metrics.recordQueueEvent("Cached link for \(videoID) not used: older than \(Int(QueueValues.Engine.maxLinkAge / 60)) min")
            return nil
        }
        guard let expires = cached.expiresAt, expires.timeIntervalSinceNow > Self.cacheMargin else { return nil }
        return cached
    }

    /// Whether `videoID` has a usable link ready (debug count and links ahead). Doesn't drop anything.
    func hasFreshLink(_ videoID: String) -> Bool {
        if SavedSongs.shared.has(videoID) { return true }
        guard let cached = streamCache[videoID], let expires = cached.expiresAt,
              expires.timeIntervalSinceNow > Self.cacheMargin else { return false }
        guard let origin = linkOrigin[videoID] else { return true }
        return Date().timeIntervalSince(origin.at) <= QueueValues.Engine.maxLinkAge
    }

    private func useCached(_ cached: ResolvedStream, for entry: QueueEntry) async throws -> ResolvedStream {
        // A fallback link may still be in its preroll ad period; never request it early.
        let wait = cached.availableAt.timeIntervalSinceNow
        if wait > 0 { try await Task.sleep(for: .seconds(wait)) }
        entryStream[entry.id] = cached
        var note = "cached URL (\(cached.source ?? "?"))"
        if wait > 0 { note += String(format: ", waited %.1f s for its ad period", wait) }
        metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: note)
        return cached
    }

    /// One extraction at a time (memory). `urgent` (the song to play now) goes before waiting prepares.
    private func acquireExtraction(urgent: Bool) async {
        guard extractionBusy else {
            extractionBusy = true
            return
        }
        await withCheckedContinuation { continuation in
            if urgent {
                extractionWaiters.insert(continuation, at: 0)
            } else {
                extractionWaiters.append(continuation)
            }
        }
    }

    private func releaseExtraction() {
        if extractionWaiters.isEmpty {
            extractionBusy = false
        } else {
            extractionWaiters.removeFirst().resume()
        }
    }

    /// Returns a cached stream if it is fresh, otherwise resolves one (one extraction at a time).
    func resolve(_ entry: QueueEntry, urgent: Bool = false) async throws -> ResolvedStream {
        if let stream = await savedStream(entry.videoID) {
            try Task.checkCancellation()
            entryStream[entry.id] = stream
            metrics.recordSolve(videoID: entry.videoID, ms: 0, background: isInBackground, timing: nil, note: "saved on the phone")
            return stream
        }
        // Its link is already on the way: asking again wouldn't be faster.
        await aheadRunning[entry.videoID]?.value
        try Task.checkCancellation()
        let network = await Connectivity.signature()
        if let cached = cachedLink(entry.videoID, network: network) {
            return try await useCached(cached, for: entry)
        }
        if backoff.isActive() && !bypassBackoffOnce {
            throw ResolverError.backingOff(until: backoff.until ?? Date())
        }
        // Light enough to run beside an extraction, so a tapped song never waits in that line.
        if let direct = try await directStream(for: entry, network: network) { return direct }
        await acquireExtraction(urgent: urgent)
        defer { releaseExtraction() }
        try Task.checkCancellation()
        // Another task may have resolved the same song while this one waited.
        if let cached = cachedLink(entry.videoID, network: network) {
            return try await useCached(cached, for: entry)
        }
        if backoff.isActive() && !bypassBackoffOnce {
            throw ResolverError.backingOff(until: backoff.until ?? Date())
        }
        bypassBackoffOnce = false
        if let last = lastExtractionFailure {
            let remaining = Self.failureSpacing - (ContinuousClock.now - last)
            if remaining > .zero { try await Task.sleep(for: remaining) }
        }

        let background = isInBackground
        let resolver = self.resolver
        let id = entry.videoID
        let start = ContinuousClock.now
        do {
            let resolved = try await withTimeout(Self.resolveTimeout, what: "Extraction") {
                try await resolver.audioStream(for: id)
            }
            keep(resolved, for: entry, network: network, since: start, background: background)
            return resolved
        } catch {
            if error is CancellationError { throw error }
            lastExtractionFailure = ContinuousClock.now
            let resolverError = error as? ResolverError
            var note = "failed: \(Self.shortReason(error))"
            if let reports = resolverError?.reports, !reports.isEmpty {
                note += " [" + reports.joined(separator: "; ") + "]"
            }
            metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                                background: background || isInBackground, timing: nil, note: note)
            if resolverError?.refusal == .unavailable, case let .refused(_, reason, reports)? = resolverError {
                metrics.recordUnavailable(Self.describeForLog(entry), reason: reason, reports: reports)
            } else {
                metrics.recordResolveOutcome(unavailable: false)
            }
            throw error
        }
    }

    /// The song's file on the phone, if it is there.
    func savedStream(_ videoID: String) async -> ResolvedStream? {
        guard let saved = await SavedSongs.shared.song(videoID) else { return nil }
        return ResolvedStream(url: saved.url, codec: "mp4a", bitrate: nil, expiresAt: nil, duration: saved.seconds,
                              timing: nil, source: "phone", availableAt: .distantPast, fallbacks: [])
    }

    /// A link from the direct way, or nil if this song needs `resolver`.
    private func directStream(for entry: QueueEntry, network: String) async throws -> ResolvedStream? {
        let id = entry.videoID
        guard !needsFullExtraction.contains(id) else { return nil }
        let background = isInBackground
        let start = ContinuousClock.now
        let directLinks = self.directLinks
        await directFailure?.value
        let outcome: DirectLinkSource.Outcome
        do {
            outcome = try await withTimeout(Self.directTimeout, what: "Direct link") {
                try await directLinks.stream(for: id)
            }
        } catch let error as TimeoutError {
            await directLinks.linkFailed()
            outcome = .unavailable(error.localizedDescription)
        }
        await logDirectNotes()
        switch outcome {
        case let .stream(resolved):
            try Task.checkCancellation()
            bypassBackoffOnce = false
            keep(resolved, for: entry, network: network, since: start, background: background)
            return resolved
        case let .unavailable(reason):
            if let reason {
                metrics.recordQueueEvent(String(format: "No direct link for %@ after %.0f ms (%@): using YouTubeKit",
                                                id, (ContinuousClock.now - start).milliseconds, reason))
            }
            return nil
        }
    }

    // MARK: Links for songs on screen (0.33.0)

    /// The list is still: fetch links for the first songs on screen, one at a time.
    func prepareLinks(_ rows: [LinksAheadRules.Row]) {
        aheadWanted = rows
        aheadAsked = 0
        guard aheadTask == nil else { return }
        aheadTask = Task {
            let network = await Connectivity.signature()
            // Picked anew each time: the list may have moved on.
            while !self.isInBackground, self.aheadAsked < LinksAheadRules.songs, let id = self.nextAhead(network: network) {
                // The song being played goes first.
                await self.loadTask?.value
                guard self.nextAhead(network: network) == id else { continue }
                self.aheadAsked += 1
                guard await self.fetchAhead(id, touched: false) else { break }
            }
            self.aheadTask = nil
        }
    }

    /// A finger rests on a song: fetch its link now.
    func prepareTouched(_ videoID: String) {
        guard needsLinkAhead(videoID, network: nil) else { return }
        Task { _ = await self.fetchAhead(videoID, touched: true) }
    }

    private func nextAhead(network: String) -> String? {
        LinksAheadRules.pick(aheadWanted) { needsLinkAhead($0, network: network) }.first
    }

    private func needsLinkAhead(_ videoID: String, network: String?) -> Bool {
        guard !backoff.isActive(), aheadRunning[videoID] == nil, !aheadFailed.contains(videoID),
              !needsFullExtraction.contains(videoID), currentEntry?.videoID != videoID else { return false }
        guard hasFreshLink(videoID) else { return true }
        guard let network, !SavedSongs.shared.has(videoID), let origin = linkOrigin[videoID] else { return false }
        return origin.network != network
    }

    /// False when no more requests may go out for now.
    private func fetchAhead(_ videoID: String, touched: Bool) async -> Bool {
        guard aheadAllowance.take(at: Date(), touched: touched) else {
            updateAheadLine()
            return false
        }
        let directLinks = self.directLinks
        let task = Task {
            let network = await Connectivity.signature()
            let start = ContinuousClock.now
            let result = try? await withTimeout(Self.directTimeout, what: "Link ahead") { await directLinks.streamAhead(for: videoID) }
            switch result {
            case let .stream(stream):
                self.streamCache[videoID] = stream
                self.linkOrigin[videoID] = (Date(), network)
                self.aheadFetched += 1
                self.metrics.recordSolve(videoID: videoID, ms: (ContinuousClock.now - start).milliseconds,
                                         background: self.isInBackground, timing: stream.timing,
                                         note: touched ? "ahead, touched" : "ahead, on screen")
            case .botCheck:
                self.aheadAllowance.botCheck(at: Date())
                self.metrics.recordQueueEvent("Links on screen: bot check for \(videoID), stopped for an hour")
            case let .nothing(reason):
                self.aheadFailed.insert(videoID)
                self.metrics.recordQueueEvent("Links on screen: none for \(videoID) (\(reason))")
            case nil:
                self.aheadFailed.insert(videoID)
                self.metrics.recordQueueEvent("Links on screen: none for \(videoID) (took too long)")
            }
        }
        aheadRunning[videoID] = task
        await task.value
        aheadRunning[videoID] = nil
        updateAheadLine()
        return !aheadAllowance.isStopped(at: Date())
    }

    private func updateAheadLine() {
        let now = Date()
        aheadDebugLine = "Links on screen: \(aheadFetched) fetched, \(aheadAllowance.used.count) requests lately, \(aheadFailed.count) failed"
            + (aheadAllowance.isStopped(at: now) ? ", stopped after a bot check" : "")
    }

    func logDirectNotes() async {
        for note in await directLinks.takeNotes() { metrics.recordQueueEvent(note) }
    }

    /// Caches and logs a new link.
    func keep(_ resolved: ResolvedStream, for entry: QueueEntry, network: String,
                      since start: ContinuousClock.Instant, background: Bool) {
        let id = entry.videoID
        streamCache[id] = resolved
        entryStream[entry.id] = resolved
        linkOrigin[id] = (Date(), network)
        networkAttempts[entry.id] = nil
        lastExtractionFailure = nil
        if backoff.level > 0 {
            backoff.succeeded()
            backoff.save()
        }
        metrics.recordResolveOutcome(unavailable: false)
        let expiry = resolved.expiresAt.map { "link expires in \(Int($0.timeIntervalSinceNow / 60)) min" } ?? "no expiry in link"
        metrics.recordSolve(videoID: id, ms: (ContinuousClock.now - start).milliseconds,
                            background: background || isInBackground, timing: resolved.timing,
                            note: "\(expiry), network [\(network)]")
        refreshDebugLines()
    }

    private static func describeForLog(_ entry: QueueEntry) -> String {
        var parts = [entry.videoID]
        if let song = entry.song {
            parts.append("\"\(song.title)\" by \(song.artist)")
            if let album = song.album { parts.append("album \"\(album)\"") }
            if let duration = song.duration { parts.append(duration) }
        }
        if let query = entry.query {
            parts.append("search \"\(query)\"" + (entry.position.map { " #\($0)" } ?? ""))
        }
        return parts.joined(separator: ", ")
    }

    // MARK: Fallback links

    /// Puts the next unexpired fallback link of `entry`'s failed link in the cache, so the next
    /// resolve uses it instead of extracting again. A direct link has none: the next resolve gets
    /// another direct link, and after a second failure goes to `resolver`. Returns where the next
    /// link comes from, or nil if nothing is left.
    func fallBack(from entry: QueueEntry, reason: String, refused: Bool = false) -> String? {
        guard let failed = entryStream[entry.id] else { return nil }
        if failed.isSaved {
            removeSaved(entry.videoID)
            metrics.recordQueueEvent("\(entry.videoID): the saved song failed (\(reason)) and was removed; streaming it")
            return "streaming"
        }
        if failed.isDirect, directRetried.insert(entry.videoID).inserted {
            streamCache[entry.videoID] = nil
            directFailure = Task { await directLinks.linkFailed(refused: refused) }
            metrics.recordQueueEvent("\(entry.videoID): direct link failed (\(reason)); getting another one")
            return "new direct link"
        }
        if failed.isDirect, needsFullExtraction.insert(entry.videoID).inserted {
            streamCache[entry.videoID] = nil
            directFailure = Task { await directLinks.linkFailed(refused: refused) }
            metrics.recordQueueEvent("\(entry.videoID): direct link failed (\(reason)); using YouTubeKit")
            return "YouTubeKit"
        }
        var rest = failed.fallbacks
        while !rest.isEmpty {
            let next = rest.removeFirst()
            if let expires = next.expiresAt, expires.timeIntervalSinceNow < Self.cacheMargin { continue }
            streamCache[entry.videoID] = next.withFallbacks(rest)
            let wait = next.availableAt.timeIntervalSinceNow
            let when = wait > 0 ? String(format: ", its ad period ends in %.1f s", wait) : ""
            metrics.recordQueueEvent("\(entry.videoID): \(failed.source ?? "?") link failed (\(reason)); falling back to \(next.source ?? "?")\(when)")
            return next.source ?? "?"
        }
        return nil
    }

    /// Writes `item`'s link to the "Links per song" log, once per link.
    func recordLink(_ item: AVPlayerItem, entryID: UUID, outcome: String, failed: Bool,
                            fellBackTo: String? = nil, error: String? = nil) {
        guard let stream = entryStream[entryID], let index = index(of: entryID) else { return }
        guard linksRecorded.insert("\(entryID)|\(stream.url.absoluteString)").inserted else { return }
        let videoID = queue[index].videoID
        let life = stream.expiresAt.flatMap { expires in linkOrigin[videoID].map { expires.timeIntervalSince($0.at) } }
        metrics.recordLink(videoID: videoID, source: stream.source, url: stream.url, expiresAt: stream.expiresAt,
                           linkLife: life, played: item.currentTime().seconds, length: entryDuration[entryID]?.seconds,
                           transfer: LinkTransfer.read(item), outcome: outcome, failed: failed, fellBackTo: fellBackTo,
                           error: error)
    }

    func recordCurrentLink(outcome: String) {
        guard let item = player.currentItem, let entryID = itemEntry[ObjectIdentifier(item)] else { return }
        recordLink(item, entryID: entryID, outcome: outcome, failed: false)
    }

    /// The next item of this song continues where `item` was, or was told to start.
    func keepPosition(of item: AVPlayerItem, entryID: UUID) {
        let position = item.currentTime()
        if position.seconds > 1 {
            resumeAt[entryID] = position
        } else if let continueAt, continueAt.entryID == entryID {
            resumeAt[entryID] = continueAt.position
        }
    }

    /// Starts the current song again with another link if its link hasn't sent anything at all.
    private func replaceSilentLink(after limit: Double) -> Bool {
        guard let item = player.currentItem, item.status == .unknown, item.loadedTimeRanges.isEmpty,
              let entryID = itemEntry[ObjectIdentifier(item)], let index = index(of: entryID) else { return false }
        // The few hundred bytes before the first piece don't count.
        let header = entryStream[entryID]?.pieces?.headerLength ?? 0
        guard LinkTransfer.read(item).bytes <= Int64(header) else { return false }
        let entry = queue[index]
        let reason = "silent for \(Int(limit)) s"
        silentLinks[entryID, default: 0] += 1
        var next = fallBack(from: entry, reason: reason)
        if next == nil {
            streamCache[entry.videoID] = nil
            next = "new extraction"
            metrics.recordQueueEvent("\(entry.videoID): \(entryStream[entryID]?.source ?? "?") link \(reason); getting new links")
        }
        keepPosition(of: item, entryID: entryID)
        recordLink(item, entryID: entryID, outcome: reason, failed: true, fellBackTo: next, error: "no answer")
        startEntry(index, userInitiated: entryID == userStartedEntry, keepNext: true, retry: true)
        return true
    }

    /// Replaces a silent link, or fails with a visible error if buffering doesn't turn into sound in time.
    func startWatchdog() {
        watchdog?.cancel()
        watchdog = Task {
            var waited = 0.0
            if let entry = self.currentEntry,
               let limit = SilentLink.limit(tries: self.silentLinks[entry.id] ?? 0) {
                try? await Task.sleep(for: .seconds(limit))
                guard !Task.isCancelled, self.state == .buffering else { return }
                if self.replaceSilentLink(after: limit) { return }
                waited = limit
            }
            try? await Task.sleep(for: .seconds(Self.bufferTimeout - waited))
            guard !Task.isCancelled, self.state == .buffering else { return }
            let reason = self.player.reasonForWaitingToPlay?.rawValue ?? "unknown"
            if let item = self.player.currentItem, let entryID = self.itemEntry[ObjectIdentifier(item)],
               let index = self.index(of: entryID), self.playbackRetries[entryID] == nil,
               let fellBackTo = self.fallBack(from: self.queue[index], reason: "buffering over \(Int(Self.bufferTimeout)) s (\(reason))") {
                self.keepPosition(of: item, entryID: entryID)
                self.recordLink(item, entryID: entryID, outcome: "buffering over \(Int(Self.bufferTimeout)) s (\(reason))",
                                failed: true, fellBackTo: fellBackTo, error: "buffering timeout")
                self.startEntry(index, userInitiated: entryID == self.userStartedEntry, keepNext: true, retry: true)
                return
            }
            self.fail("Buffering took longer than \(Int(Self.bufferTimeout)) s (reason: \(reason))", nil)
        }
    }

    func fail(_ title: String, _ error: (any Error)?) {
        watchdog?.cancel()
        prepareTask?.cancel()
        pendingTiming = nil
        trace = nil
        startNextWhenReady = false
        waitsForNetwork = false
        retryAvailableAt = nil
        player.pause()
        failure = Self.problem(of: error)
        lastErrorText = Self.clock(Date()) + " " + Self.describe(title, error)
        state = .failed
        canRetry = (error as? ResolverError)?.isPermanent != true
        updateNowPlaying()
    }

    func activateSession() {
        do {
            try AVAudioSession.sharedInstance().setActive(true)
        } catch {
            metrics.audioSessionError = "setActive: \(error.localizedDescription)"
        }
    }

    static func clock(_ date: Date?) -> String {
        date?.formatted(date: .omitted, time: .shortened) ?? "?"
    }

    /// Every domain and code in the error chain plus the top description,
    /// e.g. "CoreMediaErrorDomain -12660 < NSURLErrorDomain -1011: HTTP 403: Forbidden".
    static func errorDetail(_ error: any Error) -> String {
        if error is ResolverError || error is TimeoutError { return shortReason(error) }
        var codes: [String] = []
        var current: NSError? = error as NSError
        while let e = current, codes.count < 4 {
            codes.append("\(e.domain) \(e.code)")
            current = e.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return codes.joined(separator: " < ") + ": " + (error as NSError).localizedDescription
    }

    static func shortReason(_ error: any Error) -> String {
        if let resolverError = error as? ResolverError, let label = resolverError.shortLabel {
            return label
        }
        if error is TimeoutError { return "timed out" }
        if let urlError = error as? URLError {
            return urlError.code == .notConnectedToInternet ? "offline" : "network error \(urlError.code.rawValue)"
        }
        return error.localizedDescription
    }

    static func describe(_ title: String, _ error: (any Error)?) -> String {
        guard let error else { return title }
        var lines = [title, error.localizedDescription]
        var nsError: NSError? = error as NSError
        while let current = nsError {
            lines.append("\(current.domain) \(current.code)")
            nsError = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        if let resolverError = error as? ResolverError, !resolverError.reports.isEmpty {
            lines.append("What each client said:")
            lines.append(contentsOf: resolverError.reports)
        }
        lines.append(String(reflecting: error))
        return lines.joined(separator: "\n")
    }
}
