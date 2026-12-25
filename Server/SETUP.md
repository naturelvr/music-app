# Setting up Vela's server (0.54.0)

Done once, when 0.54.0 is built. No payment card needed for what Vela uses. Passwords go only into these websites and a password manager:
never into the chat, a file or GitHub.

## 1. The server (Supabase)
Claude does this through the Supabase connection: the free project `vela` in Europe, and [vela.sql](vela.sql) in it. Then Nikola, on
[supabase.com](https://supabase.com/dashboard):
1. **Authentication > Sign In / Providers > Email:** on, Confirm email on, at least 8 characters for a password, a code of 6 digits,
   **Secure email change off** (one code, to the new address).
2. On the same page turn on **manual linking**, so an account can connect Google later.

No redirect addresses are needed: the mails carry codes, and Google answers the app itself.

## 2. Google sign-in
Vela opens Google's page itself, so the pop-up says "google.com". There is no client secret.
1. Make a project named `Vela` on [Google Cloud](https://console.cloud.google.com), then open
   [Google Auth Platform](https://console.cloud.google.com/auth/overview): app name `Vela`, audience **External**.
2. **Data Access:** only `openid`, `userinfo.email` and `userinfo.profile`. Anything more and Google wants to check the app.
3. **Audience:** leave it on **Testing**, don't publish. Then Google's page can say "Vela" without a check, and with only those three
   everybody can sign in, without a warning and without being on a list.
4. **Clients > Create client > iOS**, Bundle ID `com.naturelvr.musicapp`. Copy the Client ID.
5. Supabase, **Authentication > Sign In / Providers > Google:** on, and paste it under **Client IDs**. Leave "Skip nonce check" off: Vela sends
   one.

## 3. The mail address that sends the codes
1. Make a new Gmail address just for Vela and turn on 2-Step Verification for it.
2. Make an [app password](https://myaccount.google.com/apppasswords) named `Vela`.
3. Supabase, **Authentication > Emails > SMTP Settings:** host `smtp.gmail.com`, port `465`, user and sender = the new address, sender name
   `Vela`, password = the app password.
4. **Authentication > Emails > Templates:** in "Confirm sign up", "Reset password" and "Change email address" replace the
   link with the code, and turn on the message that an email address was changed:
   `<p>Your code for Vela: <b>{{ .Token }}</b></p>`

## 4. Tell the build where the server is
From Supabase's **Project Settings**, the project's address and the **publishable** key (`sb_publishable_…`, never the secret one). In a
terminal, each command asks for its value (the last one is the Client ID from step 2.4):

    gh secret set VELA_SERVER_URL -R naturelvr/music-app
    gh secret set VELA_SERVER_KEY -R naturelvr/music-app
    gh secret set VELA_GOOGLE_ID -R naturelvr/music-app

## Later
- **Close sign-up:** Supabase, Authentication, "Allow new users to sign up" off. Who has an account can still sign in.
- **Paused after a quiet week:** Supabase mails a week before; opening the project and pressing Restore brings it back.
- **No backups on the free plan.** The library also stays on the iPhone, and Settings > Storage still exports it.
