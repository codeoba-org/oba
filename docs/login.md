# Login

```ruby
login :password, :magic_link, :google, :github   # in app.rb, any combination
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

## Google, GitHub and others

Each service needs a client ID and a secret, which you get from the service. Give it the redirect address of your site, and
`http://localhost:3000/login/NAME/callback` for your computer.

| Service | Keys from | Redirect address | Settings |
|---|---|---|---|
| Google | [Google Cloud](https://console.cloud.google.com/apis/credentials), type "Web application" | `https://your-site.com/login/google/callback` | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET` |
| GitHub | [Developer settings](https://github.com/settings/developers), an OAuth app. It takes one address, so make a second one for your computer | `https://your-site.com/login/github/callback` | `GITHUB_CLIENT_ID`, `GITHUB_CLIENT_SECRET` |

To add one later, put its name in the `login` line and a link on your login page:

```svelte
<a class="button quiet" href="/login/github">Continue with GitHub</a>
```

Two files handle every service: `web/login/_provider/get.rb` and `web/login/_provider/callback/get.rb`. If your app was made
without them, copy them from a new app.

If a user with the same email exists, the service logs into that account, but only when it has verified the email.

### Any service with OpenID Connect

Okta, Auth0, Keycloak, GitLab and many others speak OpenID Connect. Choose a name, and give the address of the service:

```ruby
login :password, okta: Oba::Login::OpenID.new("Okta", issuer: "https://example.okta.com")
```

The name decides the rest: the link is `/login/okta`, and the settings are `OKTA_CLIENT_ID` and `OKTA_CLIENT_SECRET`.
Keep the name afterwards, because it is stored with each user. The service must say that the email is verified (`email_verified`).
Microsoft doesn't, so it needs an adapter of its own.

### Your own adapter

For a service with plain OAuth, write a small class. oba does the redirects, the security checks and the accounts:

```ruby
# lib/discord.rb
class Discord < Oba::Login::Provider
  def title = "Discord"

  private

  def scope = "identify email"
  def authorize_url = "https://discord.com/oauth2/authorize"
  def token_url = "https://discord.com/api/oauth2/token"

  def person(answer, _saved)
    user = get("https://discord.com/api/users/@me", token: answer["access_token"])
    Oba::Login::Person.new(uid: user["id"], email: user["email"], verified: user["verified"])
  end
end
```

```ruby
require_relative "lib/discord" # at the top of app.rb

login :password, discord: Discord.new
```

`uid` is the service's ID for the person, which never changes. Only pass `verified: true` if the service checked the email:
otherwise, anybody could open the account of somebody else.

## The account page

People change their password and delete their account at `/account`. Both use `access :recent`.

The tables that `oba new` creates delete the user's rows with the user. If you use payments, call
`Oba::Payments.cancel(user)` first, or the provider keeps charging. Uploaded files need their own delete.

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
