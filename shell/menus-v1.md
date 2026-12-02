# Menus and keyboard shortcuts, version 1

Status: 2026-12-01. Suggestions written on the owner's instruction to make reasonable choices (OI-7). Each choice that is
not plain macOS or Safari practice is numbered MS-n (section 6) so it can be overruled. Built with SwiftUI `commands`
(requirement 13.1, OI-15). Items marked *system* are supplied by macOS or by the system window tab bar and need no code.
"The app" stands for the application's name; its placeholder is "TEMPUS Viewer" (requirement 13.1.7).

## 1. Menu bar

### The app

| Item | Shortcut |
| --- | --- |
| About the app | |
| Settings… | ⌘, |
| Services, Hide (⌘H), Hide Others (⌥⌘H), Show All | *system* |
| Quit | ⌘Q (the orderly stop of `host-interface/v1.md` section 8) |

### File

| Item | Shortcut | Notes |
| --- | --- | --- |
| New Tab | ⌘T | Opens a tab showing an empty address bar. |
| New Window | ⌘N | |
| Open Address… | ⌘L | Puts the focus in the address bar and selects its text. |
| Reopen Closed Tab | ⇧⌘T | Reopens the last closed tab at its address. A render that came from a does-something request is not asked again; it shows the note of `vocabulary/v1.md` 5.5. |
| Import Network or Pass… | ⌘O | Opens a `.tempusnet` or `.tempuspass` file (`network-file/v1.md`). |
| Export My Key… | | Asks for a network, then writes its `.tempuskey` file. |
| New Message… | | Opens the compose form (requirement 18.1.3). Disabled when no network has a pass. |
| Close Tab | ⌘W | Closes the window when it is the last tab. |
| Close Window | ⇧⌘W | |

### Edit

| Item | Shortcut |
| --- | --- |
| Undo, Redo | ⌘Z, ⇧⌘Z (in fields only) |
| Cut, Copy, Paste, Select All | ⌘X, ⌘C, ⌘V, ⌘A (requirement 10.4) |
| Find ▸ Find… | ⌘F (requirement 13.1.4) |
| Find ▸ Find Next, Find Previous | ⌘G, ⇧⌘G |
| Find ▸ Use Selection for Find | ⌘E |
| Find ▸ Jump to Selection | ⌘J |
| AutoFill, Start Dictation, Emoji & Symbols | *system* |

### View

| Item | Shortcut | Notes |
| --- | --- | --- |
| Reload | ⌘R | Asks again for the tab's address. Disabled for a render that came from a does-something request (requirement 12.3: an action is never repeated). |
| Stop | ⌘. | Cancels the tab's requests in flight (`cancel`); waiting regions show "could not be fetched" with "try again". |
| Show Sidebar | ⌃⌘S | The sidebar with the messages entry and its unread badge (requirement 13.1.5). |
| Show Details | ⌥⌘I | The details panel: network name, host, producer fingerprint, pass expiry (requirements 13.1 and 13.2). (MS-3) |
| Actual Size | ⌘0 | Text scale for this window, on top of the system text size. (MS-4) |
| Make Text Bigger | ⌘+ | |
| Make Text Smaller | ⌘− | |
| Show Tab Bar, Show All Tabs | *system* | |
| Enter Full Screen | ⌃⌘F *system* | |

### History

| Item | Shortcut | Notes |
| --- | --- | --- |
| Back | ⌘[ | Requirement 12.3. |
| Forward | ⌘] | |

There is no list of recent places and no Home item: history lasts only while a tab is open (`host-interface/v1.md`
HI-11), and a network has no fixed first page (MS-5).

### Window

| Item | Shortcut | Notes |
| --- | --- | --- |
| Minimize, Zoom | ⌘M *system* | |
| Show Previous Tab, Show Next Tab | ⌃⇧⇥, ⌃⇥ *system* | |
| Move Tab to New Window, Merge All Windows | *system* | |
| Select Tab 1 to 8 | ⌘1 to ⌘8 | |
| Select Last Tab | ⌘9 | |
| Networks | ⌥⌘1 | The network list window (requirement 13.1.2). (MS-2) |
| Messages | ⌥⌘2 | The messages view (requirement 18.5). (MS-2) |
| Bring All to Front, the list of windows | *system* | |

### Help

| Item | Shortcut |
| --- | --- |
| Search | *system* |
| The app Help | ⌘? |

## 2. In a page

| Key or gesture | Does |
| --- | --- |
| Tab, ⇧Tab | Moves between links, buttons and fields (with the system's keyboard navigation setting). |
| Return, Space | Activates the focused link or button. Return in a form's last text field submits it. |
| ⌘-click a link, or ⌘Return on a focused link | Opens it in a new tab, in the background. ⇧⌘-click opens it in a new tab in front. (MS-6) |
| Space, ⇧Space | Scrolls down or up a screen when no control has the focus. |
| ⌘↑, ⌘↓ | Scrolls to the top or the bottom. |
| Escape | Closes the find bar. Otherwise stops loading, as ⌘. does. |

Buttons and form submits have no new-tab form: a button sends a request, which may be does-something (MS-6).

## 3. Address bar

| Key | Does |
| --- | --- |
| Return | Goes to the address. |
| ⌥Return | Opens the address in a new tab. |
| Escape | Puts back the current address and leaves the bar. |

## 4. Context menus

| On | Items |
| --- | --- |
| A link | Open Link, Open Link in New Tab, Open Link in New Window, Copy Link Address |
| Selected text | Copy, Look Up, Search With (*system*), Speech (*system*) |
| An image | Copy Image, Copy Description |
| A button | none: its request is not shown or offered elsewhere |
| A tab | *system* items (Close Tab, Close Other Tabs, Move Tab to New Window), plus Reload |
| A message in the messages view | Reply, Copy Body, Block Sender (requirement 18.5.5) |
| A network in the network list | Rename, Export My Key…, Show Details, Remove… |

## 5. Not in version 1

Print, Save Page, View Source, Bookmarks, Reading List and Downloads. A page has no source to view, because a reply is
commands. Saving and printing are possible later. Nothing in a reply can open a menu, use a shortcut or add a menu item
(requirement 6.8).

## 6. Choices (MS-n)

- **MS-1. Safari's shortcuts wherever a viewer does the same thing** (⌘T, ⌘L, ⇧⌘T, ⌘R, ⌘., ⌘[, ⌘], ⌘1 to ⌘9,
  ⌘-click), so a Mac user's habits carry over.
- **MS-2. ⌥⌘1 and ⌥⌘2 for the networks list and the messages view**, numbered panels as in Xcode and Mail. ⇧⌘N
  and ⇧⌘M were avoided because they read as "New".
- **MS-3. ⌥⌘I for Show Details**, close to ⌘I (Get Info), which the Finder uses for something else.
- **MS-4. Text zoom per window** (⌘0, ⌘+, ⌘−), on top of the system text size that the viewer already follows
  (requirement 10.3). It is not required, but it is expected of a reading app and costs little with SwiftUI's
  dynamic type.
- **MS-5. No Home and no history list**, because neither has a meaning yet.
- **MS-6. Only links open in a new tab.** A new tab starts a render at an address, and a link is an address. A button
  or form sends a request that may be does-something, so it has no new-tab form.
- **MS-7. Reload and Reopen Closed Tab never repeat an action** (requirement 12.3). Reload is disabled for such a
  render, and a reopened tab shows the note.
