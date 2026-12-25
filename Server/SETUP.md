# Setting up Vela's server (0.54.0)

Done once, by Nikola. About four websites, no payment card needed for what Vela uses. Passwords and the two secrets below go only into
these websites and a password manager: never into the chat, a file or GitHub, except where a step says GitHub.

## 1. The server (Supabase)
1. Make an account on [supabase.com](https://supabase.com/dashboard) and a new project: name `vela`, a region in Europe, plan Free. It asks
   for a database password: save it in the password manager, Vela doesn't need it.
2. **SQL Editor** > new query > paste all of [vela.sql](vela.sql) > Run. It should say it succeeded.
3. **Authentication > URL Configuration:** Site URL `vela://signed-in`, and add the same address under Redirect URLs.
4. **Authentication > Sign In / Providers > Email:** on, Confirm email on, at least 8 characters for a password, a code of 6 digits,
   **Secure email change off** (one code, to the new address).
5. On the same page turn on **manual linking**, so an account can connect Google later.

## 2. Google sign-in
1. Make a project named `Vela` on [Google Cloud](https://console.cloud.google.com), then open
   [Google Auth Platform](https://console.cloud.google.com/auth/overview): app name `Vela`, audience **External**.
2. **Data Access:** only `openid`, `userinfo.email` and `userinfo.profile`. Anything more and Google wants to check the app.
3. **Audience > Publish app.** If the button is greyed out, leave it: with only those three, everybody can sign in anyway.
4. **Clients > Create client > Web application.** Under Authorized redirect URIs paste the callback address that Supabase shows on
   **Authentication > Sign In / Providers > Google**.
5. Copy the Client ID and Client Secret into that same Supabase page and turn Google on.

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
terminal, each command asks for its value:

    gh secret set VELA_SERVER_URL -R naturelvr/music-app
    gh secret set VELA_SERVER_KEY -R naturelvr/music-app

## Later
- **Close sign-up:** Supabase, Authentication, "Allow new users to sign up" off. Who has an account can still sign in.
- **Paused after a quiet week:** Supabase mails a week before; opening the project and pressing Restore brings it back.
- **No backups on the free plan.** The library also stays on the iPhone, and Settings > Storage still exports it.
