<div align="center">

<img src="docs/icon.png" width="128" alt="">

# Leafblower

**A leaf blower for your disk. Find the big stuff, blow it away.**

[![CI](https://github.com/navopw/leafblower/actions/workflows/ci.yml/badge.svg)](https://github.com/navopw/leafblower/actions/workflows/ci.yml)
![macOS 15 or later](docs/badges/macos.svg)
![Universal: Apple silicon and Intel](docs/badges/universal.svg)
[![Written in Blood](docs/badges/blood.svg)](https://github.com/anomalyco/blood)
[![MIT](docs/badges/license.svg)](LICENSE)

[![Download for Mac](docs/badges/download-mac.svg)](https://github.com/navopw/leafblower/releases/latest/download/Leafblower.dmg)

<img src="docs/places.webp" width="920" alt="Leafblower in 15 seconds: scanning a home folder, zooming into Movies, selecting everything that can be rebuilt, moving it to the Trash and putting it back">

</div>

Every file is a tile, and bigger tiles take more space. One look tells you where your disk went, two
clicks get you there, and what you don't need goes to the Trash. Changed your mind? `⌘Z`.

- **Fast.** 2.7 million items in under 6 seconds, and you watch the map fill up while it runs.
- **Knows what is junk.** *Rebuildable* lists caches, `node_modules`, `target` and other things your
  tools can make again.
- **Careful.** It has no code that deletes. Every item is checked again right before it moves.
- **At home on the Mac.** Liquid Glass, light and dark mode, Quick Look, pinch to zoom, full keyboard control.

## Install

1. **[Download Leafblower.dmg](https://github.com/navopw/leafblower/releases/latest/download/Leafblower.dmg)** and open it.
2. Drag Leafblower to your Applications folder.
3. Open it. macOS blocks the first launch, because the app is not notarized by Apple. Go to *System Settings →
   Privacy & Security*, scroll down, and click *Open Anyway*. You only do this once.

It runs on macOS 15 or later, on Apple silicon and Intel. To see everything, it needs Full Disk Access: click *Allow…*
at the bottom of the first screen. Leafblower opens the right settings, shows next to them what to click, and notices by
itself once it has access.

From version 2.3 on, Leafblower updates itself. The second time you open it, it asks whether it may look for new
versions on GitHub once a day and install them when you quit. You can change both in the *Leafblower* menu.
*Full Disk Access* stays on after these updates. Only if you gave it to version 2.2 or older, click *Allow…* again,
remove Leafblower from the list with *−*, and add it again, once.

## Find your way

| To do this | Use |
|---|---|
| Look into a folder | Double-click, pinch, or <kbd>⌘</kbd> <kbd>↓</kbd> |
| Go back or forward | <kbd>⌘</kbd> <kbd>[</kbd> or <kbd>⌘</kbd> <kbd>]</kbd> |
| Go up one folder | <kbd>⌘</kbd> <kbd>↑</kbd> |
| Find by name | <kbd>⌘</kbd> <kbd>F</kbd> |
| Show only one kind of file | Click the kind on the left |
| Select more than one | <kbd>⌘</kbd>-click, <kbd>⇧</kbd>-click in the list, or <kbd>⌘</kbd> <kbd>A</kbd> for the whole list |
| Give the map more room | <kbd>⌃</kbd> <kbd>⌘</kbd> <kbd>S</kbd> hides the sidebar, <kbd>⌥</kbd> <kbd>⌘</kbd> <kbd>I</kbd> the list. Drag their edges to make them wider or narrower |
| Quick Look | <kbd>Space</kbd> |
| Move to Trash | <kbd>⌘</kbd> <kbd>⌫</kbd> |
| Put it back | <kbd>⌘</kbd> <kbd>Z</kbd> |
| Scan again | <kbd>⌘</kbd> <kbd>R</kbd> |
| Scan another folder | <kbd>⌘</kbd> <kbd>O</kbd>, or drop it on the window |

## It won't eat your files

Leafblower moves things to the Trash and nothing else. It only touches what is inside your home folder,
and never:

- the home folder itself, `~/Library`, `~/Documents` and other folders macOS or your apps rely on (what
  is inside them is fine)
- anything in `~/.ssh`, `~/.gnupg`, `~/Library/Keychains` or the Trash
- the folder you scanned, or another volume

Before you confirm, it warns about Git repositories, synced folders, changes since the scan, and
contents it could not read. Right before the move it checks that the item, and every folder around it, is
still the one it scanned. `⌘Z` never replaces a file that took the old place in the meantime.

Files in the Trash are gone once you empty it, so look before you do. There is no warranty.

## Fast

| Scan time | 1.1 million items | 2.7 million items |
|---|---|---|
| **Leafblower 2** | **1.5 s** | **5.6 s** |
| Leafblower 1 (Swift) | 5.9 s | 15.1 s |

<sub>Same folders on an M5 Pro, with the file system cache warm.</sub>

- `getattrlistbulk` returns names, sizes and dates of a whole batch of files in one system call.
- Folders are opened by inode, so the kernel has no long paths to look up.
- Up to eight workers fill arrays of their own and only meet at a few counters.
- The result is one flat array, parents before children, so adding up sizes is a single loop.
- The map is drawn on the GPU. When nothing moves, the app uses no CPU.

## What the numbers mean

Sizes are space on disk, not file length. Hard links and APFS clones count once, so nothing is in the
total twice. Other volumes are not entered. Files that are only in iCloud count as zero and
are never downloaded. Local snapshots are not files, so they are not in the total.

## Hack on it

Needs Xcode and [Blood](https://github.com/anomalyco/blood) (see `package.blood` for the toolchain version).

```bash
./build.sh && open build/Leafblower.app   # also fetches packages
blood test                                # only works in temporary folders it makes itself
build/leafblower --time ~                 # time a scan, without a window

# A pretend home folder, with a plain folder as its Trash. Nothing outside it can be moved.
mkdir -p /tmp/try/home              # put some files in there
build/leafblower --sandbox /tmp/try /tmp/try/home

# Pictures of every state, without a window
blood run leafblower.snapshot.main -- FOLDER OUT_DIR
```

```mermaid
flowchart LR
  disk["disk<br><small>folder listings</small>"] --> scan["scan<br><small>8 workers</small>"] --> tree["tree<br><small>one flat array</small>"] --> layout["layout<br><small>squarified treemap</small>"] --> app["app<br><small>window, map, list</small>"]
  app -- "move, put back" --> trash["trash<br><small>rules and checks</small>"] --> mac["mac<br><small>AppKit</small>"]
```

| In `src/` | What it does |
|---|---|
| `disk` `scan` `tree` | Read folders, in parallel, into one array |
| `kind` `layout` | What a file is, and where its tile goes |
| `trash` | What may be moved, and moving it |
| `app/` | `model` is the logic, `view` and `paint` draw, `run` is the event loop, `work` the background thread |
| `mac`, `../mac/` | What needs AppKit: the Trash, menus, Quick Look, dropped folders, updates with [Sparkle](https://sparkle-project.org) |

Leafblower up to [1.0.7](https://github.com/navopw/leafblower/tree/v1.0.7) was written in Swift. Version 2
is a rewrite from scratch.

## License

[MIT](LICENSE)
