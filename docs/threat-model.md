# Threat model

What Kevin Calendar protects, from whom, and what it can't protect.

## What we protect

- What the household's events say: titles, places, descriptions, and when people are
  away or busy.
- Who can see and change which calendar.
- The addresses of subscribed calendars, which are often secrets themselves.

## Who we worry about

| Who | What they could try | What stops them |
|---|---|---|
| Anyone on the internet | Reach the service | Run it on your own network and VPN only. Every call but the health check and a secret address needs a Kevin login or an app password |
| Someone recording traffic now to decrypt later with a quantum computer | Read events on the way between phone and home | A VPN with a per-device preshared key; TLS 1.3 with X25519MLKEM768 where the phone and the ingress support it |
| Another person in the household | Read a calendar that was not shared, or what a private event says | One function decides who may do what, and every call goes through it. Tests run the calls as each role. What someone may not see is "not found"; a private event is "Busy" with its times |
| Someone who finds a secret address (`/feeds/…`) | Read that calendar | 256 random bits, of which the server keeps only a hash; made new with one tap; read-only. It works only on your network and VPN. Keep `/feeds/` out of the ingress's log |
| Someone who finds the password of another calendar app | Read and change that person's calendars | 120 random bits, of which the server keeps only a hash; one for each app, removed with one tap. It opens `/dav/` only: no settings, no sharing, no deleting of calendars. What is deleted there can be restored. It stops when the person is taken off the list of owners. It works only on your network and VPN |
| A hostile calendar file or subscription | Fill the server, or keep it busy forever | 10 MB for a file, 60 MB unpacked, 20 seconds to fetch, one second for a repeat rule. Files are read without running anything in them |
| A stranger who sends an invitation | Put events into a calendar, change or cancel one, or answer for somebody else | Kevin Email checks the mail for spam first. Only someone the person knows, with a proven address, gets an event in. An event changes only on a proven message from its organizer, and an answer counts only from that guest's address. It can never touch an event that the person made. Its words don't count as the person's own for Kevin |
| A hostile subscription address | Use the server to reach the home network | Https and public addresses only, checked at every redirect and pinned for the connection. Hosts at home need `KEVINCAL_HOST_ALLOWLIST` |
| Hostile words in an event | Run code, load something from the internet, or make Kevin do something | Flutter draws them as plain text: no web view, no remote pictures. Only web links can be tapped, and the app first shows the site that one goes to. For Kevin they are fenced data, his entry has no tools, code checks each date he gives, and a person saves |
| A hostile file at an event | Run as a page of the calendar, or fill the server | The server only gives files as plain bytes to save, never to show. 10 MB for a file and 200 MB for a person. A file that no event has is deleted after a day |
| Another person in the household | Read a file at an event that they may not see | Only who uploaded it, or sees the details of an event that has it, gets it. Nobody can attach a file that they can't read |
| Someone who gets hold of the Google access token | Read the person's Google calendars | It can only read calendars and ends after about an hour. The server gets it from Google and lends it to the person's phone, which sends it back with each call of the import. It is in no file, store or log |
| A stranger with the public app and their own server | Import with this household's project at Google | The phone only gets a one-time code, and Google swaps it only together with the secret of this server's own client. A server that shows the app this client's ID without the secret gets nothing, though Google may still ask the person first and count them. Apps from before this rule still take a token without it |
| A web page or another app that opens the calendar with an event | Put events on the calendar, or hide its own words behind Kevin's name | Such an address only fills in the editor, and a person saves. Each part is checked for its form and length. On a phone no web page can open it |
| A stolen phone | Read the kept events, or reminders on the lock screen | The copy, the list of alarms and what the widgets show are sealed with a key in the Android Keystore. The widgets are not offered for the lock screen. A locked phone shows that there is a reminder and not its title, unless Android's settings allow it. The Kevin login can be revoked in LibreChat |
| Another app on the phone | Ask for the login, or pose as a Kevin app and lend a false one | Both sides check that the other is a known Kevin app signed with the same key. What is lent is a token that lasts 15 minutes by default; only the Kevin app gets the renewal key too, for its pictures |
| A stolen backup disk | Read the store | The words of events and calendars, the files at events, and the addresses of subscriptions, are sealed with AES-256-GCM. The key is in a Kubernetes Secret, not in the backup |
| Someone with the server's logs | Learn what people do | Logs and metrics hold the kind of call and hashed ids. Never titles, places or addresses |

## What the server can see

The service holds the store's key, so while it runs it can read every calendar. Kevin
reads events only when a person asks him something, and only those that the person may
see. That runs on your own model; nothing goes to a cloud AI. Questions and answers
are not kept.

Kevin's memory is off until a person turns it on. Then the service sends their events of
the next 60 days to Kevin's inbox on the same home server: the title, place, description
and times. It leaves out calendars that others only show them, private events of others,
public holidays, and what happens more often than once a week. The inbox checks each
event for orders and secrets, and deletes its words once Kevin has read them, after a
week at the latest. An event counts as the person's own words only when nobody else ever
changed it, so what others wrote needs the person's yes before Kevin keeps it. With the
same secret, Kevin's morning summary and his chat ask for the titles and times of one day,
and the chat for those of events with some words, past ones too. They get them only while
the person's memory is on. The secret for the inbox lets this service speak for every person
there, so whoever takes over the service could read and change what Kevin remembers.

With Kevin Tasks at home, the service asks it for the open tasks of the person who is
signed in, for the days on their screen. It also passes on what that person adds,
finishes and moves. It keeps none of the titles, days and times. The secret for that lets this service speak for every person there
too, so whoever takes over the service could read and change everyone's tasks.

Saving an event tells nobody. Only when a person sends invitations do the guests get
its title, place, description, times and the other guests' addresses, by email when
they don't live here. The colour, reminders and the calendar's name stay out. The
service sends with the login of that person, so it can only use their own mailbox.
People at home see when the others are busy, and nothing about why, also for calendars
that are not shared with them.

Kevin Email hands over the invitations that come by mail with the shared secret. Who has
that secret can put events into the calendar of everyone there.

## Debug reports

The app's log says what the app did, like `call path=/v1/sync status=200`, with stack
traces. It leaves out the words of calendar events. A person sees every line before it
goes, and it goes to the home server only. The note they type is kept with
it as they wrote it, in a readable file, so it should not hold secrets. The server
keeps the 50 newest reports.

## What it can't protect

- Times, time zones and repeat rules are readable in the store, because the server has
  to search by them. A stolen backup shows when something happens, but not what.
- Whoever runs a subscribed calendar's server sees your home's address, and when it
  asks.
- Another program that reads a secret address keeps its own copy. A new address does
  not take that away.
- A place that you tap goes to your phone's maps app, and from the website to Google
  Maps. Nothing is sent before you tap.
- Another calendar app keeps its own copy of the events, and may send it on to its
  maker. Removing its password does not take that away.
- Google learns that you import your calendars, when, and your home's address.
- Anyone who sees your unlocked phone can read the widgets on its home screen. The app
  that draws the home screen can read them too.
- People you share a calendar with can copy what they see.
- An invitation that was sent can't be taken back. A cancellation doesn't delete it.
- An answer by mail counts on its From address alone, because many mail servers don't
  prove it. Someone who knows an event's id could answer for a guest.
- A deleted event stays in the store for 30 days, unless someone who may change it
  removes it from the trash. Older backups still have it after that.
- Anyone who can read the cluster's Secrets can read the store's key.
