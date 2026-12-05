# OpenDiving iOS

**The iPhone app for [OpenDiving](https://github.com/opendiving/opendiving) — an open-source,
self-hostable dive log.**

> **In development.** The app builds, runs, reads your logbook and logs dives with or without
> signal; there is nothing in the App Store and no TestFlight. To try it, build it onto your own
> phone from source — [CONTRIBUTING.md](CONTRIBUTING.md) says how, with a free Apple Account.

## What it is

A client of *your* OpenDiving server — the one you run, or [opendiving.app](https://opendiving.app)
— with no cloud of its own. The first version asks where the server is, signs in with the code or
the link sent to your email — and signs a new diver up, with a name and a username — and shows
your logbook: dives with their profile charts, trips and dive sites, in
the units your account uses. Your dive computer's files can be shared to the app from any other
app or picked from Files, and it uploads each as it arrives and shows what it becomes before
anything is written, as the web does. Or the app downloads them from the computer itself over
Bluetooth: once a computer is paired, its new dives are downloaded each time it connects, even
with the phone locked, and imported into your logbook without a review, and a notification tells
you when they are there. With two computers on one dive, the order you give your computers says
whose recording it shows. It is built for the Shearwater Perdix 3 and the Suunto Ocean, whose
support is experimental, and every other computer libdc-swift opens is untried. Dives are logged and edited
on the phone, on the web's own form; a dive begun on the phone is a draft the web can finish, and
a gear set opens as a checklist to tick at the water's edge. The profile's *Cards* holds your
check-in sheet, whose details are edited there, and your certifications, each card pictured from
the camera, the photo library or Files. Its *More* holds the rest of the logbook: the aquatic life
you have logged to browse, and gear, courses, people and contacts to add, edit and delete as on
the web, gear archived and serviced on its schedules. Every
change is made with or without signal and reaches your server when the phone can, and the pages
the phone has shown open without it.
Your account's settings are changed on the phone as on the web too — its two pictures,
signed-in devices and API keys, notifications, units, data export and the account itself — though only with signal, and a passkey is added on the phone where the build carries
the server's associated domain, and on the web everywhere else.
The profile's QR code is your connect link: whoever scans it can add you to their people,
connected to your account, and shows under *Added you* at the top of your People. A person
connected to an account shows its picture and username, and each side sees the other's.
Beside your code, the pane scans somebody else's and opens the form that adds them. A link to a
dive, a site, a trip, a person, a gear item, a course, a species or an import on the server the app
is on opens that page in the app, followed from Messages or Mail or read by the Camera where the
build carries the server's associated domain, and scanned in the pane on any build. Followed while
signed out, it opens once you have signed in, and somebody's connect link heads the sign-in with who
invited you.

## Why an app

The [web app](https://github.com/opendiving/opendiving-web) covers logging, trips, gear and
dive-profile charts. The phone is where an app can do what a browser can't:

- **C-cards in your pocket** — your check-in sheet, with every certification card, kept on the
  phone so it opens at the dive shop counter with no signal and after you have signed out, each
  card full-screen at full brightness. This one is in the first version.
- **Bluetooth download from dive computers** — pull dives straight off the wrist, no cables, no
  vendor cloud.
- **Offline-first logging** — dives happen on boats and islands without signal; log now, sync to
  your own server afterwards.

## Stack

SwiftUI on iOS 18 and later, over `OpenDivingKit`, a Swift package holding everything that is not
a view, [libdc-swift](https://github.com/deepsealabs/libdc-swift), which brings
[libdivecomputer](https://www.libdivecomputer.org/) and the Bluetooth link to dive computers, and
[libdivejson](https://github.com/divejson/divejson-c), which reads each downloaded dive into
DiveJSON exactly as the server reads the same original. It
talks to the [opendiving-api](https://github.com/opendiving/opendiving-api) REST API
with the same passwordless sign-in as the web app, by the email's code or link, and by a passkey
where the build carries the server's associated domain.

It needs a server released after v0.7.0, one that applies an import in one request: the app asks
at sign-in for a session that lasts while the phone is offline, which an older server refuses,
keeps a dive begun on the phone as a draft on the server, and imports a download from a dive
computer without a review, which a server from v0.7.0 or before holds for one instead.

## Related repositories

| | |
|---|---|
| [opendiving](https://github.com/opendiving/opendiving) | **The front door** — install, docs, and the release; start here to self-host |
| [opendiving-api](https://github.com/opendiving/opendiving-api) | FastAPI backend |
| [opendiving-web](https://github.com/opendiving/opendiving-web) | Next.js web app |

## License

Licensed under the [Apache License 2.0](LICENSE) — permissive on purpose, so
third-party clients for the OpenDiving API are welcome. The server stays
AGPL-licensed; the data stays yours.

The app links libdc-swift and libdivecomputer, both under the
[GNU LGPL 2.1](LICENSE-LGPL-2.1); [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md) names them
and the exact versions built, along with libdivejson, under the MIT licence, MapLibre Native,
under the BSD 2-Clause licence, and the Lucide icons the app's symbols draw on.
