# Login

```ruby
login :password, :magic_link, :google   # in app.rb, any combination
```

`oba new` writes the pages for the methods you choose: `web/login`, `web/signup`,
`web/password`, `web/verify` and `web/account`. They are yours to change. The security rules stay in oba.

## In your code

| Code | Does |
|---|---|
| `current_user` | the logged-in user, or `nil` |
| `login user`, `logout` | starts or ends the session |
| `return_path("/notes")` | the page the visitor wanted before login, or this one |
| `Oba::Auth.check(email, password)` | the user, or `nil` |
| `Oba::Auth.set_password(user, password)` | saves a hashed password |
| `Oba::Auth.end_sessions(user)` | logs the user out in every browser. API tokens and connected programs keep working |
| `Oba::Auth.end_api_tokens(user)` | ends all API tokens of the user, and disconnects [programs](mcp.md#connect-a-program) |

Who can open what is one line per file: see [access](routes.md#who-can-open-it).

`access :recent` asks for the password again if the login is older than 15 minutes. People without a password are asked to log
out and in again. Use it for changing the password or deleting the account.

A login lasts 30 days, and starts again with each day that it is used.

## Roles

A user has one role, stored in `users.role`. New users have `user`. The list of roles is at the top of `models/user.rb`.
To make an admin:

```
oba admin you@example.com
```

Then use `access role: "admin"`, or `current_user.admin?`.

## Google

1. Create an OAuth client at <https://console.cloud.google.com/apis/credentials>, type "Web application".
2. Add the redirect address `https://your-site.com/login/google/callback`, and
   `http://localhost:3000/login/google/callback` for your computer.
3. Set `GOOGLE_CLIENT_ID` and `GOOGLE_CLIENT_SECRET`.

If a user with the same email exists, Google logs into that account, but only when Google has verified the email.

## The account page

People change their password and delete their account at `/account`. Both use `access :recent`.

The tables that `oba new` creates delete the user's rows with the user. If you use payments, call
`Oba::Stripe.cancel(user)` first, or Stripe keeps charging. Uploaded files need their own delete.

## API tokens

```ruby
token = Oba::Auth.create_api_token(current_user, name: "My script")
```

Show it once: only its hash is stored. The program sends `Authorization: Bearer TOKEN`, and
`current_user` works in `api/`. Without `expires_at:`, a token works until you end it.

## What oba does for you

- Passwords are hashed with bcrypt. Sessions and tokens are stored only as hashes.
- The login form gives the same answer for a wrong email and a wrong password.
- A login link works once, for 15 minutes, and only after pressing a button. Mail scanners open links, too. A link for a new
  password works for 1 hour, and one that confirms an email for 24 hours, only in the browser of the logged-in user.
- If someone else signed up with your email and never confirmed it, their password stops working when you prove
  that the email is yours.
- Attempts are limited by email and by IP address.

The signup form does say when an email already has an account. This is easier for people, but it lets others
test emails, 10 per hour per IP address. If that matters for your site, use only `:magic_link`.
