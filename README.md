# StudyDock 2

A calmer place for schoolwork. A native Mac app that keeps assignments, quizzes, tests, and projects in one list, sends them to Apple Calendar and Reminders, and helps you focus on one thing at a time.

StudyDock 2 is a rebuilt Mac app. It opens the same library as StudyDock 1, so everything you already added is still there. StudyDock 1, which also ran on iPhone and iPad, is on the [`v1` branch](https://github.com/EdwardWritesCodeIGuess/StudyDock/tree/v1), and its last release is [1.1.2](https://github.com/EdwardWritesCodeIGuess/StudyDock/releases/tag/v1.1.2).

Works with [CardDock](https://github.com/EdwardWritesCodeIGuess/CardDock), the companion flashcard app: choose **Study Flashcards** on any quiz or test.

## Install

Open **Terminal** (⌘Space, type `Terminal`, press Return), paste this line, and press Return:

```sh
curl -fsSL https://raw.githubusercontent.com/EdwardWritesCodeIGuess/StudyDock/main/install.sh | bash
```

That's the whole install. It downloads StudyDock, puts it in Applications, and opens it. A short welcome guide then walks you through picking a theme and connecting Calendar and Reminders.

- Needs macOS 14 or later.
- A previous StudyDock is moved to the Trash, not deleted, and your schoolwork is kept.
- If no ready-made download exists yet, the installer builds the app on your Mac instead. That takes about a minute and needs Apple's free command-line tools; the installer opens the window that installs them if they're missing.
- To update later, run the same line again.

Prefer to do it by hand? Download `StudyDock.zip` from [Releases](https://github.com/EdwardWritesCodeIGuess/StudyDock/releases/latest), unzip it, and drag StudyDock into Applications. Because the app isn't notarized by Apple yet, macOS blocks the first open of a hand-downloaded copy: open **System Settings → Privacy & Security**, scroll down, and click **Open Anyway**. The one-line installer doesn't have this step.

## What's new in 2

| | |
|---|---|
| **Quick add** | Type `Bio quiz Friday 9am` at the top of any list and press Return. StudyDock works out the type, class, day, and time, and shows what it understood before you add it. |
| **Better dictation** | Words appear while you talk. No one-minute limit. Your class names are taught to the recognizer. One rambling sentence is split into separate assignments. On macOS 26 and later the finished recording gets a second, more accurate pass. If an AI model isn't available, the built-in reader takes over instead of showing an error. |
| **Menu bar** | The StudyDock icon shows your focus countdown and how many items need attention. Click it to add an item, check one off, start or pause a timer, or open the app. Closing the window keeps it running. |
| **Calendar & Reminders page** | One place to see everything StudyDock has put in Apple's apps, remove any of it with one click (or all of it), send more, and bring existing events and reminders into StudyDock. |
| **Themes** | Classic Dock, Ocean, Sunrise, Lavender, Midnight, Graphite, and Automatic (follows light and dark mode). |
| **Clearer menus** | Choices are shown as labeled options with a line of explanation instead of bare dropdowns. Every item has the same right-click menu, a ••• button, and hover shortcuts. Real app menus and keyboard shortcuts for everything. |
| **Flashcards** | **Study Flashcards** on any item opens its deck in CardDock, or makes one from the item's notes and files. CardDock shows a countdown to the quiz and plans review sessions that come back here. |
| **Easier setup** | One-line install, a welcome guide, and "Connect" buttons that open the right System Settings pane when access is off. |

## Using it

**Add work.** Use the quick-add box, press ⌘N for the full form, or press ⇧⌘D and say it out loud. ⇧⌘V opens a box for pasting a whole list, one assignment per line.

**Calendar and Reminders.** Homework goes to Reminders with an alert at the due time. Quizzes, tests, and projects go to Calendar with alerts a day and an hour before. Change where any single item lives from its right-click menu → **Keep In**, or choose **Remove from Calendar / Reminders** to take it out of Apple's app while keeping it in StudyDock. Pick a specific calendar or reminders list in Settings → Calendar & Reminders. Turn automatic sending off there if you'd rather send items yourself.

**Focus.** Open an item and start a focus session. You get a short plan built from your own notes and attached files, then a 5–180 minute timer. The timer survives closing the window, quitting, and sleep, and it shows in the menu bar.

**Files.** Drop PDFs, images, and notes onto an item. Text is read on your Mac (including scanned pages) and used for the focus plan.

**Flashcards.** Right-click any item (or open it) and choose **Study Flashcards** to open its deck in [CardDock](https://github.com/EdwardWritesCodeIGuess/CardDock), the companion flashcard app with flashcards, Learn, practice tests, Match, Spell, and the Drop typing game. If the item has no deck yet, CardDock offers to make one from its notes and files. A linked deck shows a countdown to the quiz or test, a daily card goal, and a button to study just today's cards. CardDock's **Up next from StudyDock** asks StudyDock what's coming up (StudyDock answers in the background with titles, classes, kinds, and dates, never your notes) and suggests which deck to make, link, or study first; that needs StudyDock 2.2. Review sessions you plan in CardDock open StudyDock's add sheet, so nothing is saved until you press Add. The two apps are installed separately, keep separate libraries, and only pass links to each other. CardDock's [HOW-IT-WORKS.md](https://github.com/EdwardWritesCodeIGuess/CardDock/blob/main/HOW-IT-WORKS.md) walks through every button, and its `INTEGRATION.md` has the link format. Run with `--demo --trace <folder in the app's container>` to save a picture of the window after each link arrives.

**School schedule.** Settings → School Day takes your classes and A/B rotation. When you give a day without a time, StudyDock suggests that class's start time.

### Keyboard shortcuts

| Shortcut | Action |
|---|---|
| ⌘N | New schoolwork |
| ⇧⌘D | Dictate |
| ⇧⌘V | Paste a list |
| ⌘1 – ⌘5 | Today, Upcoming, All, Done, Calendar & Reminders |
| ⇧⌘F | Start focus, or show the timer |
| ⇧⌘P | Pause or resume the timer |
| ⌘, | Settings |
| ⌘0 | Show the main window |

## Privacy and limits

- Schoolwork, files, text recognition, and dictation stay on your Mac. Nothing is sent anywhere unless you pick a cloud AI provider in Settings → Voice & AI (it uses your own key, stored in Keychain) or allow online speech recognition there. Both are off by default.
- Sync is one way: StudyDock → Calendar and Reminders. Edits made in Apple's apps aren't copied back. Bringing items in makes a copy and leaves the original alone.
- The library lives on one Mac. It doesn't sync between devices; the Calendar and Reminders entries do, through your Apple account.
- Focus plans quote your notes and files. They don't invent requirements, and they aren't a substitute for reading the assignment.
- PDFs: text from up to 50 pages, or on-device text recognition on up to 12 scanned pages. Files up to 50 MB.
- StudyDock 2 is Mac only. The iPhone and iPad app is StudyDock 1, on the [`v1` branch](https://github.com/EdwardWritesCodeIGuess/StudyDock/tree/v1).

## Building from source

Needs macOS 14 or later and Apple's command-line tools (`xcode-select --install`). No Xcode, third-party packages, or API keys.

```sh
git clone https://github.com/EdwardWritesCodeIGuess/StudyDock.git
cd StudyDock
bash install.sh              # build, install into Applications, open
bash Scripts/build-mac.sh    # or just build build/StudyDock.app
bash Scripts/check-core.sh   # run the behavior checks
```

If a command-line SDK is missing SwiftUI's compiler plugins, the build script tries the other installed SDKs automatically. To force one: `STUDYDOCK_SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk bash Scripts/build-mac.sh`.

Layout:

- `Sources/StudyDockCore` — models, the natural-language reader, focus plans, timers, and saving. No UI.
- `Sources/StudyDockApp` — SwiftUI screens, themes, the menu bar panel, EventKit, live dictation, file import.
- `Scripts` — build, checks, icon generation. `install.sh` is the installer.
- `Configuration` — Info.plist and sandbox entitlements.

To look around with sample data that never touches Calendar or Reminders: `open build/StudyDock.app --args --demo`.

### Releasing

Push a tag such as `v2.1.1`. The **Release** workflow builds a universal app, zips it, and attaches `StudyDock.zip` to a GitHub release, which is what the one-line installer downloads. Builds are ad-hoc signed; Developer ID signing and notarization need an Apple Developer account (`CODE_SIGN_IDENTITY` is honored by `Scripts/build-mac.sh`).
