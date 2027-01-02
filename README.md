# kevin-calendar

Kevin Calendar is a replacement for Google Calendar, with a website and a
mobile app. It is a Flutter app for Android and the web, with a small Python
server.

You sign in with your Kevin login, or try the demo without a server. On an
Android phone where another Kevin app is signed in, it opens signed in, and
signing out signs out all of them
([kevin-shared-login](https://github.com/kevin-the-llm/kevin-shared-login)).

- **Your days.** Schedule, day, 3 days, week, month and year. Events can repeat, be
  dragged, and be found by their words. Links and places open with a tap, past titles
  are suggested, and the app asks before it follows you to another time zone. Deleted
  events stay in the trash for 30 days. Birthdays come back every year, with the age if
  you know the year. Descriptions can have bold and italic words, lists and named links.
  Every screen works with a keyboard and a screen reader.
- **Files.** An event can have files, like tickets, of up to 10 MB each.
- **Video calls.** An event can have the link of a call, with a button to join. With a
  site like Jitsi Meet at home, the app makes the link.
- **Away from home.** The Android app shows its own sealed copy, takes changes, and
  sends them when it is back. It reminds you with the app closed, without any push
  service.
- **On your home screen.** The Android app has two widgets: your coming days in a list,
  and a whole month. They work with the app closed. Tap an event, a day or the plus to
  open it in the app.
- **Your calendars.** Bring them in from Google with one tap on Android, or from other
  apps as files, and take them out as files. Subscribe to a calendar from a link, or
  to a country's holidays.
- **On paper.** Print the days that are on the screen.
- **Your tasks.** With [Kevin Tasks](https://github.com/kevin-the-llm/kevin-tasks) at
  home, your open tasks are drawn between your events. You can add, finish and
  reschedule them here too. Everything else about a task is in Kevin Tasks.
- **Sharing.** People at home can share calendars, and each chooses who sees what.
- **Guests.** Invite people at home, or anyone with an email address when you have
  [Kevin Email](https://github.com/kevin-the-llm/kevin-email). Answer invitations with
  yes, maybe or no, and find a time at which everyone at home is free.
- **Kevin.** He fills in an event from a sentence, and answers questions about your
  days, on your own model. He only writes words. You save. If you turn on Kevin's
  memory, he also reads your coming events and reminds you of what to bring.

Other calendar apps, like Apple Calendar, Thunderbird and DAVx5, can read and change
the same calendars (CalDAV, see below).

To run it at home, use the [kevin-deploy](https://github.com/kevin-the-llm/kevin-deploy)
chart (`calendar.enabled`). The app comes from the
[Kevin F-Droid repo](https://github.com/kevin-the-llm/fdroid). What it protects, and
what it can't, is in [docs/threat-model.md](docs/threat-model.md).

The repo comes from
[repo-template](https://github.com/kevin-the-llm/repo-template). An admin runs
`./setup.sh kevin-the-llm/kevin-calendar` once to apply the repo settings and
rulesets and to list missing secrets.

## Where the code goes

| Path | What |
| --- | --- |
| `app/` | The Flutter app, for Android and the web. The release APK is built unsigned, and `scripts/build-apk.sh` signs it |
| `server/` | The Python service (`kevincal`), its `requirements.txt`, `requirements-dev.txt` and `tests/` |
| `web/` | The image that serves the app's web build, built from the repo root |
| `docs/` | The threat model |
| `shared/api/` | The API between the app and the server (OpenAPI), with example JSON that both sides test against. Change it first, in its own pull request |

## Service settings

Every setting is an environment variable.

| Variable | Meaning |
| --- | --- |
| `KEVINCAL_CHAT_URL` | LibreChat, to check logins. `https://`, or `http://` to a Service inside the cluster |
| `KEVINCAL_OWNERS` | Whole email addresses allowed to use the calendar, comma-separated. Empty lets nobody in |
| `KEVINCAL_STORE_KEY` | The store's encryption key. Make one with `python -m kevincal.store.crypto` |
| `KEVINCAL_CA_FILE` | Optional: a CA file for LibreChat and allowed hosts, if their certificates are not public |
| `KEVINCAL_HOST_ALLOWLIST` | Optional: hosts at home that a subscription may read, comma-separated. All others must be on the public internet |
| `KEVINCAL_DB` | The store's file, default `/data/kevincal.db` |
| `KEVINCAL_TZ` | The time zone of people who never picked one, default `TZ`, then UTC |
| `KEVINCAL_LIBRECHAT_EMAIL`, `KEVINCAL_LIBRECHAT_PASSWORD` | Optional: the service's own LibreChat login, to ask Kevin. Its `calendar-helper` entry must have no tools. Without them all but Kevin works |
| `KEVINCAL_INBOX_URL`, `KEVINCAL_INBOX_SECRET` | Optional: kevin-server's inbox, and the secret its services share (`MCP_TRUSTED_SECRET`). Then each person can turn on Kevin's memory, and he gets their coming events. `https://`, or `http://` to a Service inside the cluster |
| `KEVINCAL_TASKS_URL`, `KEVINCAL_TASKS_SECRET` | Optional: Kevin Tasks' service, and the secret that Kevin's services share (`MCP_TRUSTED_SECRET`). Then each person sees their own open tasks between their events, and can change them. `https://`, or `http://` to a Service inside the cluster |
| `KEVINCAL_TASKS_WEBSITE` | Optional: the `https://` address of Kevin Tasks' web app, for "Open in Kevin Tasks" in a browser |
| `KEVINCAL_MAIL_URL` | Optional: Kevin Email's service, to invite people who don't live here. It sends from the mailbox of the person who invites. `https://`, or `http://` to a Service inside the cluster |
| `KEVINCAL_SERVICE_SECRET` | Optional: the secret that Kevin's services share (`MCP_TRUSTED_SECRET`). Then Kevin Email can hand over the invitations and answers that come by mail |
| `KEVINCAL_GOOGLE_CLIENT_ID`, `KEVINCAL_GOOGLE_CLIENT_SECRET` | Optional: this server's web client at Google, for "Import from Google" (see below). Without both, the app has no such import |
| `KEVINCAL_VIDEO_CALL_SITE` | Optional: an `https://` site where any name is a new video call, such as a Jitsi Meet. Then the app can make a link for a call. Without it a person pastes one |
| `KEVINCAL_DEBUG_DIR` | Where the app's debug reports are kept, default `debug-reports` next to the store's file |
| `KEVINCAL_VPN_NETS` | Your VPN's client networks, so the app can say how it connected |
| `KEVINCAL_LOG_KEY` | Optional: the key that hides ids in the logs, so they match across restarts |
| `KEVINCAL_PORT`, `KEVINCAL_METRICS_PORT` | The API (8080) and Prometheus `/metrics` (9100). `/metrics` has no login: never publish 9100 |

The web app and the API share one host. The ingress sends `/v1/`, `/feeds/`, `/dav/`
and `/.well-known/caldav` to the service and everything else to the web image. A path
under `/feeds/` is a secret, and one under `/dav/` can say something about an event, so
keep those out of the ingress's log. Calendar files to import need a
body size of 14 MB. The web image passes sign-in calls at
`/kevin/api/auth/` to LibreChat at `KEVIN_CHAT_URL` (default
`http://librechat:3080`), so the login cookie belongs to the calendar's host. It
writes its nginx config at start, so `/etc/nginx/conf.d` must be writable.

LibreChat limits sign-in tries by address. The web image takes the person's
address from the ingress's `X-Real-IP` header, and believes it only from
`KEVIN_INGRESS_NETWORK` (default `10.0.0.0/8`). Set that to your cluster's pod
network. If it is wrong, the whole household shares one limit.

Kevin's prompts are in `server/kevincal/kevin/prompts/`. After a change to one, run
`python -m kevincal.kevin.evaluate` where the service runs. It tries made-up cases
on the real model.

## Other calendar apps

The settings have "Sync with other calendar apps". It makes a password for each app,
and shows the address and user name to type there. The service speaks CalDAV (RFC
4791) with sync tokens (RFC 6578) at `/dav/`, so changes go both ways.

- An app that doesn't know your home's own certificate refuses to connect. Install the
  certificate on that device first.
- Calendars are made, renamed, shared and deleted in Kevin Calendar only. Another app
  can change the events in those that the person may change.
- Reminders belong to one person. Those that another app sends are that person's only.
- There are no tasks, and no invitations go out: each app sends its own.

## Import from Google

The Android app's settings have "Import from Google", if the server has its own
client at Google. It needs no computer: Google asks the person once, and the app
brings in every calendar that they can change there. The web app doesn't have it.

Google only answers an app that it knows. Whoever signs the APK registers it once, at
[console.cloud.google.com](https://console.cloud.google.com):

1. Make a project, and turn on the **Google Calendar API** in it.
2. In **Google Auth Platform**, make an app with the audience **External**, and publish
   it (**In production**). In testing, Google ends each permission after 7 days.
3. Under **Data access**, add the scope
   `https://www.googleapis.com/auth/calendar.readonly`.
4. Under **Clients**, make one of the type **Android** with the package name
   `io.github.kevin_the_llm.kevincalendar` and the SHA-1 of the certificate that signs
   the APK. `apksigner verify --print-certs` shows it. No key goes into the app.
5. Make one more client, of the type **Web application**, and leave its addresses
   empty. Kevin Email's will do. Give the server its ID and secret, as
   `KEVINCAL_GOOGLE_CLIENT_ID` and `KEVINCAL_GOOGLE_CLIENT_SECRET`. Google shows
   the secret only once.

The secret keeps strangers out. The phone gets a one-time code, and Google swaps it
for access only for a server that has the secret. So someone who installs the public
app and runs their own server can't import with your project: their app shows no
button. The access can only read calendars, ends after about an hour, and is not kept.

Until Google has verified the app, it warns each person that it is not, and lets 100
people in for as long as the project exists.

The home server must be able to reach `oauth2.googleapis.com` and
`www.googleapis.com`.

## Debug reports

The settings have "Send debug logs", and after a crash the app asks once. The
person sees every line before it goes. The app's log says what the app did, with
statuses and stack traces, and leaves out the words of calendar events. The server
keeps the 50 newest reports as JSON files, and asks Kevin what went wrong. To read
them:

    kubectl -n kevin exec deploy/<calendar deployment> -- ls /data/debug-reports

## What a pull request goes through

| Check | What it does | Required |
| --- | --- | --- |
| `server` | `scripts/test-server.sh`: the server's tests, in its own Python image | yes |
| `app` | `scripts/validate-app.sh`: the analyzer and the Dart tests | yes |
| `android` | `scripts/build-debug-apk.sh` | yes |
| `images` | `scripts/build-images.sh`, build only | yes |
| `qa-phone` | `scripts/qa-phone.sh`: uses the real app on a test phone | yes |
| `qa-website` | `scripts/qa-website.sh`: uses the real website in Chrome | yes |
| `review / review` | Claude code review. Clean: the merge bot approves and turns on auto-merge | yes |
| `security-review / security-review` | Claude security review. Clean: the security bot approves | yes |
| `pr-title / pr-title` | The title is a Conventional Commit | no |
| `description / description` | The description has no project-thread line | no |

Both QA checks run the steps in `app/integration_test/qa_test.dart`. A pull
request that adds a screen adds a step for it there. They use the app's demo, so
no server is started for them. `qa-phone` then also shows the widgets, and looks for the
demo's events in them.

Keep the job ids as they are, or the check names stop matching the rulesets in
`.github/rulesets/`.

The release bot's own pull requests skip every check. The rulesets let that bot
(app id 6191379), and no one else, merge without them. Only that bot can push to
its `release-please--` branches, so no one can slip code into such a merge.

## Releases

A `fix:` or `feat:` title that lands on main ships a release. release-please
opens a PR that bumps `VERSION` and writes `CHANGELOG.md`, and the release bot
merges it at once. The first release is 0.1.0. Then `release.yml`:

1. pushes `ghcr.io/kevin-the-llm/kevin-calendar:<version>` and `kevin-calendar-web:<version>`;
2. builds and signs `kevin-calendar-<version>.apk` and `.aab`. Without the
   `ANDROID_SIGNING_*` secrets it makes no APK;
3. signs SLSA build provenance for all of them;
4. makes the GitHub release `v<version>`;
5. starts the Publish workflow in
   [fdroid](https://github.com/kevin-the-llm/fdroid).

F-Droid offers the app only once `fdroid` knows it: add the repo to
`source_repositories` in its `scripts/fetch-apks.sh`, and add a
`metadata/<application id>.yml`.

Google Play lets an app use `USE_EXACT_ALARM`, which the reminders need, only when
its listing declares a calendar as the app's core function. Declare that when you
put it there.

A release takes about 12 minutes. What merges in the meantime ships in the next
one. If it changes a workflow file, GitHub may refuse to create the release
that is running (HTTP 403), and the next push to `main` makes it instead.

## License

Apache License 2.0. See [LICENSE](LICENSE).
