<!--
SPDX-FileCopyrightText: 2026 missing-foss

SPDX-License-Identifier: GPL-3.0-or-later
-->

# Changelog

What changed for someone using Trobar desktop, by version, in the
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) shape. A release's date
is its tag's. Versions before 0.11.0 are in the git log.

## [Unreleased]

## [0.13.2]

0.13.0 and 0.13.1 were tagged but never released: the release run of each
stopped on something missing from the release machines, not on the app.
Everything below ships first in 0.13.2.

### Added

- Releases carry an SBOM for each archive (`<archive>.cdx.json`, CycloneDX
  1.7) and a `SHA256SUMS` file listing the archives and SBOMs. The SBOM lists
  every package in `pubspec.lock`, each pub.dev package with its checksum;
  the packages that come with the Flutter SDK, the engine among them, at the
  Flutter version the release is built with.

- Sync logs: each sync writes what it did to a file in a `logs` folder beside
  the app's settings, and the last 20 are kept. **Show sync logs** on the start
  screen opens the folder. A log names each track by its id and its path on
  the card, with each question asked and its answer, and never holds the
  token, the server's address or anything from the files.

- Playlists in a player's own format: on a device set to the Hidizs profile
  on the server, playlists are written as `.m3u` files in the card's
  `playlist_data` folder, as Hidizs players expect. That format has no room
  for Trobar's marker line, so the app keeps a record in `.trobar/` of what
  it wrote: it replaces or deletes such a file only while it is still exactly
  what Trobar wrote, and one edited on the player becomes the person's own.
  The app also tells the server whether the card has a `playlist_data`
  folder, so the device can suggest the profile. It needs a server that
  knows player profiles; with an older one nothing changes.

- When a card's list of the files it held at pairing can't be read (a write
  cut short), the card screen now says that deletions are paused on that
  card. Syncs already deleted nothing from it in that case; until now they
  did so without a word. The note goes once the list can be read again.

- Before it downloads, a sync tells the server about the music on the card
  that Trobar didn't put there, with its tags. A track the person already
  has there, copied by hand after pairing, isn't downloaded beside it: the
  server takes their file for it and never deletes it. Tags are read once
  and kept in the card's `.trobar` folder until the file changes. With an
  older server, which doesn't know this, the sync goes on as before.
- A newly paired card sends the tags of the music it already holds (artist,
  album, title and length, read from FLAC, MP3, M4A, Ogg Vorbis and Opus
  files) along with its file list. A server that knows them matches a library
  copied onto the card by hand, in its own folders, so it isn't downloaded a
  second time; the files stay where they are.
- A file the card held when it was paired is never deleted by a sync, even
  once the server has matched it to a library track and later removes that
  track from the device (with **Keep device content** turned off, say): the
  track leaves the device's list and the file stays.
- A newly paired card that already held files says so on the card's
  screen: how many there were, and that Trobar keeps them and never offers
  them for deletion.

- Each sync reports how much music on the card Trobar didn't put there: a
  library copied by hand, and tracks kept after they left the server. The
  server shows it on the device's storage bar, counts it in the folder's use
  against the music size limit, and auto-fit fills only the space it leaves.
  Hidden folders, such as a desktop's trash on the card, are left out.

- Tracks whose files left the server are no longer deleted from the card on
  their own. A manual sync asks: keep them on the card for good, delete them
  (asked twice), or decide later; when the card has no copy, forget them. An
  automatic sync only says so, with Decide. A download the server answers
  with 404 is said the same way, not as a failure.

### Changed

- After a sync that was stopped, or whose card stopped answering, the card
  screen's status line reads *Interrupted: 2 downloaded, 0 removed* instead of
  *Synced: …*, above the message saying what happened. The counts are still
  what it did before it stopped.

- When the card can't hold everything a sync would download, what fits is
  downloaded, in the order the server lists it, and the message says how
  many tracks were left out and their size. Until now nothing was
  downloaded. A track the server transcodes counts at the server's estimate
  of its size on the card, rather than not at all.

- Files that were on a card when it was paired are never offered for
  deletion afterwards: they were there before Trobar. Cards paired before
  this version are not covered.
- Deleting files Trobar didn't put on the card asks a second time, with how
  many and how much space, when the deletion includes music or more than 20
  files.

### Fixed

- The sync summary counts only the playlists it actually wrote. A playlist
  already on the card as it is isn't written, and was counted anyway, so a
  sync with no changes said one was written.
- A card is listed once when it can be reached by two paths, as on systems
  where `/media` is a link to `/run/media`. Before, it showed twice.
- A running sync shows which track it's writing, of how many, with a bar
  and the megabytes written for that track and for the whole sync. A
  track counts once it's on the card, not when it starts, and the card's
  free space is measured again after each track. Before, a large track
  looked frozen and the counter ran a track ahead.
- The questions about missing tracks and tracks no longer on the server
  speak of one track as one, in English and French (*Son fichier…*, *Le
  laisser supprimé*, *Voir lequel*, *L'oublier*). The missing-tracks
  question lists the tracks it asks about.
- A card unplugged during a sync is said: the sync stops, says how many
  tracks were copied, and sends a notification even when the window is in
  front. Before, the message vanished and the app went back to idle.
- A downloaded track is written through to the card before the server
  counts it as there. A card pulled out just after a download no longer
  leaves a track the next sync reports as missing; it's downloaded again,
  without a question.
- The sync's summary counts what its questions deleted: stray files
  deleted from the card and copies of tracks no longer on the server.
- What the system keeps on a card is left out of every scan: a desktop's
  trash (`.Trash-1000/`, `.Trashes/`), the `._` and `.DS_Store` files macOS
  writes, and its index folders are no longer offered for deletion as stray
  files, sent at pairing, or counted as music on the card. Other names with
  a leading dot are music like any other, such as an artist named ".38
  Special", which before was left out of the music counted on the card.

## [0.12.0]

### Added

- Pair with a short enrollment code.
- Stop a sync, and leave during one without breaking it.
- A failed download is tried again, and an original resumes where it stopped.
- Playlists made on the card are sent to the server.
- Last sync says what became of the playlists and where unknown entries went.
- Automatic syncs say what they left undecided, and orphans can be picked one by
  one.
- A card's space is reported on Windows.
- A one-time thank-you card on Home, after 50 successful syncs.
- The Occitan rosette and five themes.

### Changed

- Cards are found when the system says a volume arrived, not by probing every
  8 seconds.
- An unattended sync decides nothing for you.
- A sync says up front when the downloads can't fit, and stops when the card fills.
- A stalled server times out instead of syncing forever, and a refused pairing
  says so and offers to pair again.
- Dates follow your language, with decimal commas and plurals that agree.
- AIFF counts as audio on the card, and `.alac` is dropped.
- macOS: the build you download isn't sandboxed any more, so it can still find
  your cards wherever macOS mounts them once it is signed.
- Support links go to Ko-fi, with a line saying what the money pays for.

### Fixed

- A playlist you made on the card is never offered for deletion.
- On Windows, no dialog for an empty drive, and only a removable drive root
  counts as removable.
- One scan runs at a time, each folder has a time limit, and the right user is
  used under sudo.
- Two volume arrivals close together both stay listed.

## [0.11.0]

### Added

- Local folder sync targets are discovered and remembered.
- A device manifest is uploaded right after a fresh pairing, and recovery keeps
  going across retries.

### Fixed

- The Material icons font is credited under its real licence, CC BY 4.0.
