# Setting up Vela's server (0.54.0)

Done once. Everything here is free and needs no payment card. **Passwords and codes go only into these websites and a password manager:** never
into the chat, a file or GitHub.

Done by Claude on 25 Dec 2026: the free project `vela` in Frankfurt with [vela.sql](vela.sql) in it. Checked there: each account reads only its
own library, only one iPhone saves, 40 MB at most, deleting an account deletes its library, and nobody gets in without signing in.

Since 25 Dec 2026 also [sync.sql](sync.sql), after `vela.sql`: any number of devices save to one library (0.58.0 and the Linux app).

## 1. A Gmail address just for Vela
It sends the codes, and people see it as the sender.
1. Make the address at [accounts.google.com/signup](https://accounts.google.com/signup).
2. Turn on [2-Step Verification](https://myaccount.google.com/signinoptions/twosv) for it.
3. Make an [app password](https://myaccount.google.com/apppasswords) named `Vela`: 16 letters, needed once in step 3.

## 2. Google sign-in
1. On [Google Cloud](https://console.cloud.google.com/projectcreate) make a project named `Vela`. (The new Gmail address can own it.)
2. Open [Google Auth Platform](https://console.cloud.google.com/auth/overview) and press **Get started**: app name `Vela`, audience
   **External**, and the new Gmail address wherever it asks for one.
3. [Data Access](https://console.cloud.google.com/auth/scopes): add only `openid`, `.../auth/userinfo.email` and `.../auth/userinfo.profile`.
   With anything more, Google wants to check the app.
4. [Audience](https://console.cloud.google.com/auth/audience): leave it on **Testing**, don't press Publish.
5. [Clients](https://console.cloud.google.com/auth/clients) > **Create client** > **iOS**, name `Vela`, Bundle ID `com.naturelvr.musicapp`.
   Copy the **Client ID** (it ends in `.apps.googleusercontent.com`). It is needed in steps 3 and 4.

## 3. Supabase
1. [Emails > SMTP Settings](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/auth/smtp): turn on custom SMTP. Sender email and username: the new Gmail address. Sender name: `Vela`. Host:
   `smtp.gmail.com`. Port: `465`. Password: the app password.
2. [Emails > Templates](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/auth/templates): in the three below, replace the whole text (message body, not the preview).

   **Confirm sign up**, subject `Your code for Vela`

       <p>Your code for Vela:</p><h2>{{ .Token }}</h2><p>If you didn't ask for it, ignore this mail.</p>

   **Reset password**, subject `Your code for a new password`

       <p>Your code for a new password in Vela:</p><h2>{{ .Token }}</h2><p>If you didn't ask for it, ignore this mail.</p>

   **Change email address**, subject `Your code for Vela`

       <p>Your code to use this address for Vela:</p><h2>{{ .Token }}</h2><p>If you didn't ask for it, ignore this mail.</p>

   Further down on the same page, turn on the message **Email address changed**.
3. [Sign In / Providers](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/auth/providers): turn on **Allow manual linking** and **Confirm email**, and save.
4. On the same page open **Email**: Secure email change **off**, minimum password length **8**, OTP length **6**. Save.
5. On the same page open **Google**: turn it on, paste the Client ID under **Client IDs**, leave the secret empty and "Skip nonce checks"
   **off**. Save.

## 4. Tell the build where the server is
The build reads three values from GitHub's secrets. Each command asks for its value: the address
`https://mlksupuenqsykblcrswh.supabase.co`, the publishable key, and the Client ID from step 2.5.

    gh secret set VELA_SERVER_URL -R naturelvr/music-app
    gh secret set VELA_SERVER_KEY -R naturelvr/music-app
    gh secret set VELA_GOOGLE_ID -R naturelvr/music-app

The publishable key starts with `sb_publishable_` and stands under [API Keys](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/settings/api-keys). **Never the secret key** (`sb_secret_`).

## Later
- **Close sign-up:** [Sign In / Providers](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/auth/providers), "Allow new users to sign up" off. Who has an account can still sign in.
- **At most 30 mails an hour** at first ([Rate Limits](https://supabase.com/dashboard/project/mlksupuenqsykblcrswh/auth/rate-limits)).
- **Paused after a quiet week:** Supabase mails before; opening the project and pressing Restore brings it back.
- **No backups on the free plan.** The library also stays on the iPhone, and Settings > Storage still exports it.
