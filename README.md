<p align="center">
  <img src="docs/images/icon.png" width="128" alt="FeedHafen icon">
</p>

<h1 align="center">FeedHafen</h1>

<p align="center">
  Mastodon, Pixelfed, Bluesky and Eurosky in one calm timeline, on Mac, iPhone and iPad.<br>
  <a href="README.de.md">Deutsch</a>
</p>

---

<p align="center">
  <img src="docs/images/en/main-window.png" width="820" alt="FeedHafen on the Mac: accounts on the left, the shared timeline in the middle, a conversation on the right">
</p>

If you use several networks, you usually keep switching apps. FeedHafen brings the home timelines of all your accounts together and remembers where you stopped reading. It talks directly to your services, without a server of its own. *Hafen* is German for harbor.

The app is in development (version 1.0). You can try it in a free test through TestFlight, see [feedhafen.ileif.de](https://feedhafen.ileif.de/en/).

## Features

- **One shared timeline.** The posts of all accounts, newest first. Every post shows which account it came through; a post that arrives through several accounts appears only once. Each account can also be read on its own.
- **Your place stays put.** New posts arrive at launch, every two minutes while the app is open, and when you refresh, without moving what you are reading. A counter shows how many new ones are above. Posts of the last days can be read offline.
- **React.** Reply, share, favorite and quote, and vote in Mastodon polls. You choose which of your accounts acts.
- **Write.** Posts with pictures, image descriptions, mentions, hashtags and links, and polls on Mastodon.
- **Pass on.** Bring a post to another of your accounts: your own in full, those of others as a card with a link.
- **Notifications** of all accounts in one list, **profiles** with follow and unfollow, and the **server timelines and feeds** each service offers.
- **Search.** Posts, people and hashtags through all accounts at once or one of them, as far as the service offers it. A pasted link opens the post.
- **Pictures and web pages in the app.** Pictures, videos and links open without leaving FeedHafen; for web pages you can choose the browser instead. A click on a hashtag shows its newest posts.
- **Folders.** Lists of your own, mixed from hashtags and the local posts of any Mastodon servers, on all your devices.
- **From other apps.** FeedHafen is in the share menu for web pages and text; a selection in Safari brings its source.
- **Shortcuts.** Publish or prepare posts, reply, get posts and notifications, search posts, people and hashtags, follow people, find a post by its link, share or favorite it, or turn it into Markdown.
- **Several devices.** Accounts and reading positions are shared through your own iCloud.
- **Accessible.** Adjustable text size, image descriptions and labels for VoiceOver. The interface is in English and German.

<p align="center">
  <img src="docs/images/en/iphone-ipad.png" width="720" alt="FeedHafen on the iPhone with the shared timeline and on the iPad with timeline and conversation">
</p>

All people and posts in the pictures are invented.

The **[manual](docs/manual.md)** explains how everything works.

## Requirements

- macOS 27, iOS 27 or iPadOS 27, or later
- To build: Xcode 27 and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- To share accounts between devices: a paid Apple developer account for signing, the same Apple Account on all devices, and iCloud Keychain turned on

## Building

Get the source code, then in its folder:

```sh
xcodegen generate
open FeedHafen.xcodeproj
```

Choose **My Mac** or a simulator and **Product ▸ Run** (⌘R). This works without a developer team; every device then keeps its accounts to itself.

**Signing:** To run the app on an iPhone or iPad and to use iCloud, create `Config/Signing.local.xcconfig` (ignored by Git) with your team ID and an identifier of your own:

```
DEVELOPMENT_TEAM = YOURTEAMID
APP_BUNDLE_ID = com.yourname.feedhafen
CODE_SIGN_IDENTITY = Apple Development
CODE_SIGNING_REQUIRED = YES
#include "Sync.xcconfig"
```

Leave out the last line if you do not have a paid account: iCloud needs one. FeedHafen then cannot receive anything from the share menu.

| Script | Purpose |
|---|---|
| `scripts/check.sh` | runs the tests and builds for Mac and iOS |
| `scripts/install.sh` | builds and installs on all connected iPhones and iPads |
| `scripts/testflight.sh` | archives the app for iOS and macOS; `--upload` also runs all checks, raises the build number and sends both to App Store Connect |
| `scripts/export-icon.sh` | creates the app icon from `Design/` (needs `rsvg-convert` and ImageMagick) |

## Signing in

- **Mastodon and Pixelfed:** Enter the name of your server and allow access on its page in the browser. FeedHafen never sees your password.
- **Bluesky and Eurosky:** Use your handle and an app password, which you create in the account settings of the service. FeedHafen refuses your main password.

## Privacy

- No server of its own, no ads, no tracking.
- Credentials are kept only in the keychain, and in your iCloud Keychain if you use several devices.
- The account list and reading positions are in the app's iCloud storage, posts of the last days only on the device.
- To complete a conversation, the app asks the public interface of the Mastodon server a post comes from, without credentials. For a link preview it opens the linked page: while you write, and while you read only for accounts whose server makes no previews, such as WordPress. These servers see your IP address, as with a visit in the browser.

## How it is built

Swift 6 and SwiftUI, without third-party packages.

| Folder | Content |
|---|---|
| `App/` | the interface for Mac, iPhone and iPad |
| `Packages/SocialCore/` | everything without an interface: services, timeline, storage, sync, with tests |
| `project.yml` | source of the Xcode project, which is not checked in |
| `SPEC.md`, `DECISIONS.md` | requirements and decisions, in German; comments in the code refer to them, such as A28 or D-048 |

## Bug reports and ideas

Bug reports and ideas are welcome. I do not accept pull requests at the moment.

## No warranty

FeedHafen is provided as is, without warranty: I promise neither freedom from errors nor further development, nor an answer to every report or question. Use it at your own risk.

## License

© 2026 Leif Jensen-Pistorius. All rights reserved.

The source code is published for reading. You may build it and try it out for yourself. Distributing or selling it, changed or unchanged, is not allowed. The full text is in [LICENSE](LICENSE).

FeedHafen is an independent project and is not affiliated with Mastodon, Pixelfed, Bluesky or Eurosky.
