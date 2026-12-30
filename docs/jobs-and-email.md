# Jobs and email

## Jobs

A job is work that shouldn't make a visitor wait. Jobs are kept in your database, so they survive a restart
and need no extra server.

```ruby
# jobs/send_welcome.rb
class SendWelcome < Oba::Job
  def call(user_id)
    user = User.find_by(id: user_id) or return
    send_mail "welcome", to: user.email, subject: "Welcome to #{site.name}", email: user.email, link: url("/notes")
  end
end
```

```ruby
SendWelcome.later(user.id)
SendWelcome.in(10 * 60, user.id)      # seconds
SendWelcome.at(tomorrow, user.id)
```

- Pass ids, not records. Arguments must be text, numbers, true, false, nil, arrays or hashes with text keys.
- `oba dev` runs jobs and schedules too.
- A failed job is tried again after 10 seconds or more, and then with growing waits, up to 10 times. Change it with
  `retries 3`. Jobs that gave up are in the [admin panel](admin-and-backups.md), where you can run them again.
- **A job can run twice**, for example after a crash. Write it so that the second time does no harm.

## Schedules

```ruby
schedule "every day at 03:00 Europe/Istanbul", CleanUp     # in app.rb
schedule "every 15 minutes", FetchRates
schedule "0 9 * * 1", WeeklyReport                         # cron works too
```

Always name the time zone. Without it, the time zone of the server counts.

With several servers, each run still happens once. If the app was off at that time, the job runs once when it is back.

## Email

An email is a Svelte file in `mail/`:

```svelte
<!-- mail/welcome.svelte -->
<script lang="ts">
  let { email, link }: { email: string; link: string } = $props()
</script>

<p>Hello {email},</p>
<p><a class="button" href={link}>Write your first note</a></p>

<style>
  .button {
    color: #b4421f;
    font-weight: 600;
  }
</style>
```

Send it from a job, a form or a page:

```ruby
send_mail "welcome", to: user.email, subject: "Welcome", email: user.email, link: url("/notes")
```

- `to`, `subject`, `from` and `reply_to` belong to the email. **Everything else becomes a prop of the Svelte file.**
- Props are text, numbers, times, lists and hashes. A time arrives as text, so format it in Ruby. A whole record is refused, so its other columns can't slip into an email.
- If the Svelte file uses a prop that you didn't pass, the email isn't sent and you get an error. For a value that can be
  missing, pass `nil`.
- `mail/layout.svelte` wraps every email. `getSite` and `t` from `$oba` work here too, and so do your own components.
- Links need the full address, so make them with `url("/notes")`.
- `<style>` goes into the email itself. Email programs know much less CSS than browsers, so keep it simple. Buttons that
  need JavaScript don't work.
- oba makes the plain text version. For an email without a Svelte file, pass `text: "..."` instead of a name.

Where it goes:

- **On your computer** emails are kept, not sent: <http://localhost:3000/_oba/mail>.
- **In tests** they are in `emails`, with their props. `oba test --ssr` draws them too.
- **Online** Node draws them, and `oba start` runs it for you. Set `SMTP_URL` and `MAIL_FROM`, such as
  `smtp://user:password@smtp.example.com:587`. Any provider works. Write special characters in the password as `%40` and so on,
  because it's a URL.

Send emails from a job. A slow mail server then slows down nobody.
