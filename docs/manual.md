---
erstellt: 2026-12-25
geändert: 2026-12-26
---
<p align="center">
  <img src="images/icon.png" width="96" alt="FeedHafen icon">
</p>

# FeedHafen: Manual

[Deutsch](manual.de.md)

FeedHafen shows your Mastodon, Pixelfed, Bluesky and Eurosky accounts in one app, on Mac, iPhone and iPad. This manual describes version 1.0. All people and posts in the pictures are invented.

**Contents**

1. [Add an account](#add-an-account)
2. [The window](#the-window)
3. [Read](#read)
4. [React](#react)
5. [Write](#write)
6. [Notifications](#notifications)
7. [Profiles](#profiles)
8. [Search and discover](#search-and-discover)
9. [Folders](#folders)
10. [On iPhone and iPad](#on-iphone-and-ipad)
11. [Several devices](#several-devices)
12. [Settings](#settings)
13. [Share from other apps](#share-from-other-apps)
14. [Shortcuts](#shortcuts)
15. [Keyboard](#keyboard)
16. [If something does not work](#if-something-does-not-work)
17. [Privacy](#privacy)

## Add an account

Click **Add Account…** in the sidebar and choose the service. On iPhone, the command is under **Accounts**.

<img src="images/en/manual-sign-in.png" width="440" alt="Add Account window with service, handle and app password">

**Mastodon and Pixelfed**

1. Enter the name of your server, for example `mastodon.social`.
2. Click **Continue in Browser**.
3. Allow access on your server’s page. FeedHafen never sees your password.

**Bluesky and Eurosky**

1. Click **Create App Password…**. The page of Bluesky for it opens in the browser. Sign in there, for Eurosky with `eurosky.social` as the provider, create an app password and copy it.
2. In FeedHafen, enter your full handle without the @, and the app password.
3. Click **Sign In**. FeedHafen refuses your main password. With iCloud Keychain, the sign-in also reaches your other devices.

You can add as many accounts as you like, including several with the same service.

**Remove an account:** Right-click the account and choose **Remove Account…**. Its credentials and stored posts are deleted. The account itself stays with the service.

## The window

<img src="images/en/main-window.png" width="820" alt="Main window on the Mac with sidebar, timeline and conversation">

- **Left:** Home, Notifications, Search, folders and your accounts. A number shows how much is new.
- **Middle:** the posts of the chosen view. Above them are the buttons **Refresh** and **New Post**.
- **Right:** what you have opened, for example a conversation or a profile. The arrow takes you back.

## Read

**Home** mixes the posts of all accounts, newest at the top. Click an account to see only its posts. The lower right corner of a post names the service it came through. A post that arrives through several accounts appears only once.

**New posts** arrive when the app starts, when you come back to it, and every two minutes while it is open. You can also refresh yourself: with the button, or by pulling the list down at its top.

**Your place stays** when new posts arrive. A line **New Posts** separates them from those you already know. The button above the list shows where you are:

- **↑ 17** in gray: 17 posts are above, all known.
- **↑ 5** in blue: 5 posts are above, all new.
- **5 new · ↑ 20** in blue: 20 posts are above, 5 of them new.

The first click takes you to where the new posts begin, the next one to the very top. A menu offers both: on the Mac behind the small arrow beside it, on iPhone and iPad when you touch and hold the button.

If a jump to the top passed new posts by, a curved arrow appears there. It takes you back to where you stopped reading.

| You click | This opens |
|---|---|
| a post | the conversation |
| a quoted post, framed inside another one | its conversation |
| a person’s picture or name | the profile |
| a hashtag | its newest posts |
| a picture or video | the large view |
| a link | the web page, in the app |

You can enlarge **pictures** and page through several pictures of a post. If a picture has a description, the **ALT** button shows it.

<img src="images/en/manual-picture.png" width="560" alt="Picture view with buttons for paging, the description and sharing">

Posts with a **written warning** stay closed until you open them. If only the pictures or videos carry a **content warning**, the setting in your account decides whether they are covered. You can change that under **Settings > Reading**. You can read posts of the last seven days without a network.

**Translate:** Choose **Translate…** in the **…** menu of a post. The translation of the system opens. On iPhone and iPad you can choose another app for it in the system settings under **Apps > Default Apps**; on the Mac, Apple always translates.

## React

Below every post are the buttons to **reply** (the speech bubble with the number of replies), **share** and **favorite**, one for the system’s **share menu**, and **…** for more commands. Clicking share or favorite again takes it back.

- **Which account acts?** The account that received the post. To use another one, right-click the symbol. On iPhone and iPad, touch and hold it. There you also see who shared or favorited.
- **Quote…** puts your own words above the post, where the service and the author allow it.
- **Pass On To…** brings a post to another of your accounts, even in the other network. Your own posts are taken over with text and pictures, those of others as a card with a link. You see the draft first.
- **Vote** in polls on Mastodon.
- **Delete…** is available for your own posts.

### Mute and block

Both are in the menu of a post and of a person, and in the profile behind **…**. FeedHafen asks first and names the account that acts. It applies at the service, so in other apps as well.

- **Mute…** hides the posts of the person, who is not told.
- **Block…** works in both directions. On Bluesky and Eurosky, anyone can look up who blocks whom.
- **Take it back** in the profile of the person.

Mastodon accounts from earlier have to **sign in again** once for this. Your reading position and posts stay.

Right-click posts, people, pictures and accounts to see every command that is possible there. On a quoted post, this lets you follow the person or open the post in the browser.

## Write

Click **New Post** or press ⌘ N.

<img src="images/en/manual-compose.png" width="620" alt="Compose window with text, hashtag and link preview">

1. **Choose the account at the top.** A new post goes out through exactly one account.
2. **Write your text.** The lower right corner shows how many characters are left.
3. **Insert something if you like.** The bar below offers pictures, mentions, hashtags, links and emoji, and depending on the service a content warning and a poll.
4. **Click Send** or press ⌘ ↩.

- **Mention people:** Type @ and at least two characters to get suggestions.
- **Describe pictures,** so that people who cannot see them know what they show. If a description is missing, FeedHafen reminds you before sending.
- **Links:** A link gets a preview. Remove it with the x.
- **Pixelfed:** A new post needs at least one picture.

### What applies from your account?

FeedHafen follows what you have set at your service: the visibility, the content warning for pictures, and who can reply or quote. You can choose differently for a single post. That is what the button with the language code is for, for example **EN**:

| Choice | Services | Meaning |
|---|---|---|
| **Language** | all but Pixelfed | FeedHafen recognizes it while you write and sends it along. If it is wrong, choose another one here. |
| **Cover Pictures** | Mastodon, Pixelfed | Others see the pictures only after a click, even without a written warning. |
| **Who Can Reply** | Bluesky, Eurosky | everyone, nobody or certain groups |
| **Who Can Quote** | Mastodon 4.5 or later, Bluesky, Eurosky | everyone or nobody, on Mastodon also followers only |

A hand on the button shows that not everyone can reply or quote.

FeedHafen does not change the settings in your account. You do that on the website of the service; the links are under **Settings > Reading**. If FeedHafen cannot get the settings of a new account, it sends nothing and tells you why.

### If sending fails

If sending fails, your text stays. FeedHafen never sends anything a second time by itself.

> **Who can read this?** On Mastodon you choose the visibility. On Bluesky and Eurosky, posts are **always public**, even if they address a person with @name. FeedHafen neither shows nor sends private messages of the Bluesky chat.

## Notifications

<img src="images/en/manual-notifications.png" width="620" alt="Notifications of all accounts with a private mention">

Replies, mentions, shared and favorited posts and new followers of all accounts are in one list. You can react to replies and mentions right there.

A **Private mention** from Mastodon carries a lock: only the people mentioned can see it. If you reply, the draft names everyone who will be able to read your answer.

FeedHafen sends no notifications to the system. The numbers in the app show what is new.

### New posts of certain people

To miss nothing from somebody, click the **bell** in their profile. Filled means on. **Notify Me…** in the menu of a post or person does the same. New posts then appear in the notifications.

- Your account has to follow the person. On Bluesky and Eurosky, they can restrict the bell or turn it off.
- Pixelfed does not offer this.
- The bell applies at the service, so in its own app as well. That app can send a banner to your lock screen.

## Profiles

<img src="images/en/manual-profile.png" width="820" alt="A person’s profile in the right column">

Click a picture or name to open the profile. There you can **follow** or **unfollow** the person and see whether they follow you. Click “Following” or “Followers” to see the people. The line below names which of your accounts acts.

To open your own profile, right-click your account and choose **My Profile**.

## Search and discover

<img src="images/en/manual-search.png" width="560" alt="Search for “harbor” with posts from several services">

Open **Search** in the sidebar or press ⌘ F; on iPhone it is under **Discover**. Type something and press Return.

- You find posts, people and hashtags, through all accounts or just one.
- If you start with @ or #, people or hashtags come first.
- Paste the link to a post to open it in FeedHafen.
- Not every Mastodon or Pixelfed server searches posts.

**More timelines** are above the posts of a single account:

<img src="images/en/manual-account.png" width="620" alt="A single account with Home, Explore, Server and World">

- **Mastodon and Pixelfed:** Explore (popular right now), Server (your server) and World (all known servers). A server can switch them off.
- **Mastodon:** also your own lists. Newer versions call them “Custom Feeds”. You create them on the website of your server.
- **Friendica:** your circles that have somebody in them, and channels you made yourself. FeedHafen does not show built-in channels, groups and empty circles.
- **Bluesky and Eurosky:** your pinned feeds and all your lists of people, pinned or not.

On the Mac and iPad all lists are also right in the sidebar, in the group **Lists** between folders and accounts. You can collapse it like the folders. On iPhone you find lists under **Discover** with the account.

A new list appears when you return to FeedHafen or open the account. This can take a minute.

**List or folder?** A list collects people, belongs to one account and is created at the service. A folder collects hashtags and servers across all accounts and is created in FeedHafen.

**Reading people only in the list:** At Mastodon every list has the switch “Hide members in Home”.

- When it is on, your server leaves new posts by these people out of the home timeline. They are then missing from the common home timeline in FeedHafen, too, and appear only in the list.
- Posts that FeedHafen has already loaded may stay.
- If you follow the same person with another account, they still appear through that one.
- Bluesky and Eurosky have no such switch.

## Folders

A folder is a list of its own beside the home timeline. It mixes posts with certain hashtags and everything that is written publicly on certain Mastodon servers, newest first.

<img src="images/en/manual-folder.png" width="820" alt="Folder “Harbor &amp; Sea” with posts from several services">

1. Choose **New Folder…** in the sidebar; on iPhone it is under **Discover**.
2. Enter a name, and hashtags or the addresses of servers.
3. **Save**.

- **Hashtags:** All your accounts are asked for them.
- **Servers:** You do not need an account there. When you add a server, FeedHafen asks it whether it shows its posts. Some show them only to people who are signed in, among them mastodon.social; the window then says so.
- **Reacting:** To reply, share, favorite or show the conversation, the server of one of your accounts looks up the post. This needs an account at Mastodon or Pixelfed.
- **Muted and blocked people:** Another server does not know your list. These people can appear there again after reloading.
- **Change or delete:** with the button with the sliders or the context menu of the folder.
- **On all devices:** With iCloud your folders appear everywhere.

The posts are only in the folder, not in the home timeline. A folder always starts at the top.

## On iPhone and iPad

<img src="images/en/manual-iphone.png" width="820" alt="iPhone with Home, a conversation and Accounts">

On **iPhone**, the bar at the bottom leads to Home, Notifications, Discover and Accounts. The blue button starts a post. The settings are under **Accounts**, behind the gear.

On **iPad** you see the columns as on the Mac. In a narrow window, FeedHafen looks as it does on iPhone.

Instead of right-clicking, touch and hold posts, people and pictures. In the opened post, touching and holding selects the text so that you can copy it. The commands are behind **…** there.

## Several devices

FeedHafen shares accounts and reading positions through your own iCloud.

- **Requirement:** All devices use the same Apple Account, and iCloud Keychain is turned on.
- **Accounts:** Sign in on one device and the account appears on the others. Remove it and it disappears everywhere.
- **Reading position:** When you read on with one device, another follows, usually within seconds. How fast depends on iCloud. Nothing jumps while you are scrolling.
- **Without a network:** Your position is passed on later. The place where someone read last counts.

## Settings

On the Mac with ⌘ , and on iPhone and iPad through the gear.

<img src="images/en/manual-settings.png" width="480" alt="Settings for the text size with a preview">

- **Appearance:** text size with a preview.
- **Reading:** open web pages in FeedHafen or in the browser; media with a content warning **As in the Account**, **Always Show** or **Always Cover**. The links to the settings of your accounts are here, too. **Reset to Account Settings** drops what you have set differently in FeedHafen, including the language used last.
- **Read Aloud:** a voice for each language and the speed.
- **Accounts:** add, sign in again, remove.

## Share from other apps

Hand web pages and text to FeedHafen through the share menu of another app, for example from Safari or Notes. A small window shows the draft. **Open FeedHafen** takes you there right away. With **OK** you stay in the other app, and the draft opens as soon as you go to FeedHafen. There you choose the account and send it.

- **Web page:** The draft contains the link.
- **Quotation with its source:** Select the text in Safari, then share the **page**. The draft contains the quotation and the link. With **Share…** right in the menu of the selection, only the text arrives, because Safari leaves out the address there.
- **FeedHafen is missing in the share menu?** On iPhone and iPad it is behind **More** the first time.

## Shortcuts

In Apple’s **Shortcuts** app, FeedHafen offers these actions:

- **Write:** Publish Post, Prepare Post, Reply to Post
- **Read:** Get Posts, Get Notifications, Get Posts of Person, Get Posts with Hashtag, Find Post by Link, Get Post as Markdown
- **Search:** Search Posts, Search People, Search Hashtags
- **React:** Share Post, Favorite Post, Follow Person, Notify About New Posts
- **Open:** Open FeedHafen at home, notifications, search or an account

Where a person is needed, their handle as text is enough. **Take Back** undoes sharing, favoriting, following and the bell.

Before publishing, replying, sharing and following, a shortcut asks. You can turn that off in the action.

When writing, the settings of your account apply as long as the action says **As in the Account**. These fields may need a word:

- **Picture Descriptions:** one line per picture, in the same order as the pictures.
- **Warning Text:** People see it first and have to open the post. **Cover Pictures** also works without a text.
- **Language:** If you leave it empty, FeedHafen recognizes it.
- If a service does not know a field, the action says so and sends nothing.
- Pictures can be JPEG, PNG, HEIC, WebP or GIF, for example, but not SVG.

For a shortcut in the share menu, let it receive URLs and start with **Find Post by Link**.

## Keyboard

On the Mac, and on an iPad with a keyboard, single keys move through the columns. The column you are in shows a colored frame, the sidebar a white one in the chosen entry. At the start nothing has a frame; Tab marks the first visible post. If you click or tap somewhere, the keys continue there.

| Keys | Effect |
|---|---|
| J or ↓ | next entry |
| K or ↑ | previous entry |
| Space | show the marked post on the right and stay in the list |
| L, → or Return | open the marked post and go right |
| H or ← | one page back, then one column to the left |
| Tab | next column; on the right through person, links, pictures, quote and preview of the post |
| ⇧ Tab | the same backward |
| Escape | the whole post again |
| V | read aloud what is marked; once more: stop |

**To open a quote:** open the post with Return, press Tab until the quote has a frame, then Return. H goes back. Links, pictures and profiles open the same way. To vote in a poll, use the mouse or a finger.

H leads as far as the sidebar, where J and K switch between Home, Notifications, Search, folders, lists and accounts. In Search, Tab leads from the search field to the results and ⌘ F back into it. While you write, these keys simply type. None of them sends, shares or favorites anything.

| Keys | Command |
|---|---|
| ⌘ N | New Post |
| ⌘ ↩ | Send |
| ⌘ R | Refresh |
| ⌘ F | Search |
| ⌘ ← or ⌘ [ | Back |
| ⌘ + / ⌘ − / ⌘ 0 | Larger, smaller, standard text size |
| ⌘ 0 | Open the main window again if it is closed (Mac) |
| ⌘ , | Settings |

### Read Aloud

V reads the marked post aloud, or without a mark the one open on the right: name, text, picture descriptions and quote. If you have chosen only a part with Tab, such as the quote, FeedHafen reads just that. V or Escape stops it, and so does moving on, or a tap or click beside the post. Without a keyboard, also on the iPhone, “Read Aloud” is in the “…” menu of the post.

FeedHafen recognizes the language from the text and uses a matching voice. In the settings under “Read Aloud” you choose a voice for each language, listen to it and set the speed. You can download better voices in the system settings under Accessibility; the Siri voices are not available to other apps. FeedHafen reads covered posts only once you have opened them. Everything happens on the device.

### Commands for Posts

These commands apply to the marked post, otherwise to the one open on the right. They are also in the Post menu. Share and Favorite work at once, as with a click; pressed again they undo it.

| Keys | Command |
|---|---|
| ⇧ ⌘ R | Reply |
| ⇧ ⌘ T | Share |
| ⇧ ⌘ F | Favorite |
| ⇧ ⌘ K | Quote |
| ⇧ ⌘ P | Show Profile |
| ⇧ ⌘ U | Translate |
| ⇧ ⌘ C | Copy Link |
| ⇧ ⌘ B | Open in Browser |

## If something does not work

| What you see | What helps |
|---|---|
| Orange triangle at an account | Point at it to see the reason. If the sign-in has expired: right-click, **Sign In Again…** |
| An account is missing on another device | Check iCloud Keychain on both devices. The settings name accounts whose sign-in is still on its way. |
| The reading position does not follow | Check that both devices have the same version and the same Apple Account. |
| A post you sent is missing | Wait a few seconds, then refresh. |
| “This account’s server cannot find the post.” | React with the account that received the post. |
| The search finds no posts | Not every server searches posts. Search through all accounts. |

There is also a short guide in the app: on the Mac in the **Help** menu, on iPhone and iPad in the settings.

## Privacy

- FeedHafen talks directly to your services and has no server of its own. There are no ads and no tracking.
- Credentials are kept in the keychain, and in iCloud Keychain if you use several devices.
- Posts of the last days are stored only on the device. FeedHafen does not report to the services what you have read.
- For link previews while writing, FeedHafen opens the linked page. While reading, it does so only for servers that make no previews themselves, such as WordPress.
- For a translation, the text of a post goes to the system’s translation or the app chosen there, but only when you ask for it.
- To complete conversations, FeedHafen also asks other Mastodon servers, without your credentials.
