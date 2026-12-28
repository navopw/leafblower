# Product

<!-- impeccable:product-schema 1 -->

<!-- Written from README.md, AGENTS.md and the owner's brief for the interface rework. Facts marked
     "inferred" are not confirmed. -->

## Platform

macos

A native app for macOS 15 or later, written in Blood and drawn with Metal. There is no web page, no CSS and
no DOM, so `impeccable detect` has nothing to read. Look at it with
`blood run leafblower.snapshot.main -- FOLDER OUT_DIR`.

## Users

People whose Mac is running full and who want to know why. They are at home in the Finder. Many are
developers, with caches and build output that pile up (inferred from the *Rebuildable* list).

## Product Purpose

Shows what fills the disk, as a map where bigger things take more space, and moves what is not needed to the
Trash. It worked when someone finds the big stuff in one look and trusts the app enough to act on it.

## Positioning

It has no code that deletes. Every item is checked again right before it moves, and ⌘Z puts it back.

## Operating Context

Opened now and then, when space runs out. The window sits next to the Finder and is compared with it. One
scan covers up to millions of items and takes seconds.

## Capabilities and Constraints

- Scan a folder or disk, zoom into folders, filter by kind, search by name, list the largest files and what
  tools can rebuild, Quick Look, show in the Finder, move to the Trash, undo.
- Moves only what is inside the home folder, and never the folders macOS or apps rely on.
- Updates itself from GitHub releases, signed, and only if the user agreed. Nothing else uses the network.
- Uses no CPU at rest. Smallest window: 1000 × 540 points.
- Words: *Trash*, *Rebuildable*, *Places*, *Kinds*. The interface is in English.

## Brand Commitments

- The name, and the pixel leaf in dark green (`docs/icon.png`).
- Clean, calm and serious. No playful gradients, no capsules.
- Round corners only where macOS itself draws them.

## Product Principles

1. The map comes first. Everything else makes room for it, and nothing lies on top of it.
2. Say exactly what will happen, before it happens, and how to take it back.
3. Look and behave like a part of macOS.

## Accessibility & Inclusion

Text has a contrast of at least 4.5:1, also on glass. No animation with *Reduce motion*, no glass with
*Reduce transparency*. Everything works from the keyboard. Colours stay apart for people who do not see red
or green.
