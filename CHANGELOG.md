# Changelog

[Português](docs/pt-BR/CHANGELOG.md)

## 0.0.25

- The source code, scripts and developer documents are now in English, so more people can take part. Your Macs, passwords and permissions stay as they were, and this version talks to 0.0.24 on the other side.
- The message shown when an address belongs to another Mac points to **General**, where the button to remove a computer is now.
- The Mac installer warns in English too when someone is connected remotely.

## 0.0.24

- The options are better organised: new **Privacy** and **App** tabs, the scale now sits next to the resolution, and the name and removal of a Mac are in **General**. The Advanced tab is gone.
- The Mac user name no longer depends on upper or lower case. If you type the full name instead of the short one, the Mac says so.
- Removing a saved computer asks first.
- Connecting to a Mac that is already open in another window brings that window up instead of dropping it, even when the address is different.
- Text copied on the Mac keeps its line breaks in older Windows programs.
- Cancelling a copy while the folder is still being listed no longer leaves it open on the Mac.
- Files brought from the Mac leave the PC's temporary folder after an hour, unless they can still be pasted.
- The Mac's log no longer grows for weeks while the app stays open.
- Someone who has not signed in can no longer change the language of the messages you see, nor write false lines in the Mac's log.
- A file list with absurd sizes, or a log that cannot be written, no longer closes the app.

## 0.0.23

- Other programs on the Mac can no longer slip code into the app to use its screen and keyboard permissions.
- Files copied together from the Mac whose names would become the same on Windows, such as `Photo.png` and `photo.png`, now all arrive: the second one gets a number. Before, one replaced the other without warning.
- Closing the window at the moment it reconnects now tells the Mac, so it locks at once.
- If the Mac fails to lock, it keeps trying, and its monitor only comes back on after it locks.

## 0.0.22

- You choose what happens when the network drops: the Mac locks at once, or waits 1 or 5 minutes for you. It also notices the drop sooner, in about 8 seconds.
- Copying files gets less in the way of the mouse, sound and picture when you are away from home. On weak mobile networks the copy itself may take longer.
- Pasting a large copy from a Mac menu works in more places, such as Finder, without having to paste again.
- Interrupted copies no longer leave files behind on the Mac, and old ones are removed without reopening the app.
- The licenses of the components inside the Windows app now come with it.

## 0.0.21

- When the network gets worse, the automatic quality no longer goes up for a moment before going down, and it no longer drops when the network gets better.
- Copying files no longer holds up the mouse and keyboard (to the Mac) or the picture and sound (from the Mac). On slow networks, files travel in smaller pieces.
- Closing the window during a copy to the Mac tells the Mac right away, so it locks without waiting for the copy.
- The Windows app tells you when there is a new version, and opens its page if you click. It asks GitHub at most once a day, never downloads anything, and can be turned off under Advanced.
- The Mac no longer keeps in memory what is typed on its lock screen.

## 0.0.19

- Quitting the Mac app while someone is connected says plainly that remote access will be lost.

## 0.0.17

- The Mac accepts connections before anything else when its app opens.

## 0.0.11 – 0.0.16

- The Mac is locked even if its app quits or crashes during a session, when "Lock when I disconnect" is on.
- Your saved Macs survive a damaged or busy settings file.
- Video comes back by itself after the graphics card or its driver restarts.
- Both sides tell each other their version. Older versions still connect.
- The Mac menu has a switch that turns remote access on and off, and shows the status. Its icon fills in while someone is connected.
- A new settings window: connection details, permissions, Dock icon, language and version.
- You choose whether the app shows in the Dock. The Mac app follows the first language in your list that it speaks.
