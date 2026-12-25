# Overview

Aulumic Converter converts music files into FLAC, APE (Monkey's Audio), ALAC (Apple Lossless), WAV, AIFF or DSF. The original files are never touched.

- **Add files:** Click Add files or Add folder, or drop files and folders on the window. A folder is read with all its sub folders.
- **Choose a format:** Pick it on the tab Format, beside the list. The column New file shows at once what each file becomes.
- **Choose a place:** The tab Save to says where the new files go, with an example.
- **Start:** Click Start. While files are being converted, the button is called Cancel.
- **The line at the bottom:** Says what Start will make of the list and where the new files go.
- **Files it reads:** FLAC (.flac), WAV (.wav), AIFF (.aiff, .aif, .aifc), Apple Lossless and AAC (.m4a), raw AAC (.aac), MP3 (.mp3), Ogg Vorbis (.ogg, .oga), Opus (.opus, and inside .ogg and .oga files), Monkey's Audio (.ape), WMA Lossless (.wma) and DSD (.dsf, .dff). A cue file (.cue) adds the music files it names. Other files are left out of the list.
- **Light or dark:** The sun or moon button in the title bar switches between the light and the dark look.

# The list

- **Original:** What each file is now, such as FLAC 24 / 96: the format, the bit depth and the sample rate. It appears a moment after a file is added.
- **New file:** What each file becomes with the present settings. Unchanged means that the file already has the wanted format.
- **State:** How far each file is: Waiting, a percentage, Done, Copied, Kept, Skipped (a file with the new name exists already), Failed or Cancelled. Done, damaged means that the original isn't whole: the new file is made, with silence where the music can't be read.
- **Albums:** The files of a folder stand together under a row with the album's name, the number of tracks and the folder, also when they were added at different moments. They're in the order of their names, with track 2 before track 10.
- **More about a file:** Click a file to see its channels, length, size and tags in the line under the list. When a file failed or its original is damaged, that line says why. Click an album's row for its tracks, length and format.
- **Remove and Clear:** Take files off the list. A selected album row takes all its tracks with it. The files themselves stay where they are.
- **Files that are done:** Start leaves them out and converts the rest. After a change of the settings they're converted again. Files added to a list that is completely done replace it.
- **Lossy files:** An MP3, AAC, Vorbis or Opus file can be converted too. The new file is lossless, but it holds the sound of the original, so it doesn't sound better.
- **Files that can't be read:** An HE-AAC file, a WMA file that isn't WMA Lossless, or an APE file made before Monkey's Audio 3.99 gets the state Failed. No new file is made.
- **Cue sheets:** A file with a cue sheet is listed track by track, and every track becomes a file of its own.

# Format tab

- **Convert to:** FLAC (.flac), APE (.ape), ALAC (.m4a), WAV (.wav), AIFF (.aiff) or DSF (.dsf). Only the settings that fit the chosen format are shown.
- **Lossless:** FLAC, APE and ALAC make files smaller without losing anything. Played back, a converted file gives exactly the samples of the original, bit for bit. WAV and AIFF hold the same samples uncompressed.
- **ALAC:** The lossless format for iPhones, iPads, Macs and Apple's Music app.
- **Sample rate:** Same as the original keeps it. A fixed rate gives every file that rate. "At most 96 kHz" only lowers files with a higher rate, and leaves the others as they are.
- **Bit depth:** Same as the original keeps it. MP3, AAC, Vorbis and Opus files have no bit depth and become 16 bit; DSD files become 24 bit. FLAC, APE and ALAC hold 16 or 24 bit, so a 32-bit file becomes 24 bit. WAV and AIFF also hold 32 bit.
- **FLAC compression:** A higher level gives smaller files but takes longer. Every level is lossless.
- **APE compression:** Fast, Normal, High or Extra high. A higher level gives smaller files but takes longer to make and to play. Every level is lossless.
- **DSD rate:** DSF only. The first choice keeps the rate of a DSD original; every other file becomes DSD64.
- **Files that are FLAC already:** The name follows the chosen format. Files that already have the format, the sample rate and the bit depth that were chosen stay as they are; when the new files go to another folder, they're copied exactly as they are, tags included. Convert them again makes new files of them too, for example at another compression level.
- **More than two channels:** APE and ALAC files get one or two channels here, so surround files are mixed to stereo. In the other formats they keep their channels as long as the sample rate stays the same.

# Save to tab

- **Save the new files:** Next to the originals, in a new folder next to the originals, or in another folder. In another folder every album keeps its own folder.
- **Name of the new folder:** For the second choice. The folder is made next to each original file.
- **Example:** Shows where the new file of the first track goes and what it's called. What is new is in colour.
- **If the new file is there already:** Skip this file, replace it, or keep both: the new one then gets (2) in its name. The originals in the list are never replaced.
- **Copy covers and booklets too:** Copies the pictures and PDF files in an album's folder to its new folder, also from folders without music in it, such as Scans. This only happens when all the music files of that folder are in the list. Files that are there already stay as they are.

# Options tab

- **Prevent clipping:** A file or album that would clip is converted a second time, a little quieter. While that runs, the list shows pass 2 of 2 and the line at the bottom says by how much.
- **Copy the tags:** Takes over the tags and the cover inside the file. A file marked as recorded with pre-emphasis keeps its mark even when this is off, so Aulumic plays the new file with de-emphasis too; a DSD file that becomes PCM loses it.
- **Mix surround to stereo:** Files with more than two channels are always mixed down to stereo.
- **Volume of DSD files:** How loud a DSD file becomes as FLAC, WAV or another PCM format. +6 dB is the usual level.
- **Resampler quality:** Applies when the sample rate changes. Ultra high is the standard; it takes hardly more time than the lower settings.
- **Processor cores:** Each core converts one file. More is faster but uses more CPU.

# Albums

Tracks in one folder belong together when they have the same format and the same album name in their tags. When the sample rate changes or DSD is involved, the start and end of a track are converted together with a little of the tracks beside it. That way the music runs on from track to track without a gap, as on the album.

- **Several tracks at once:** The tracks of an album are converted at the same time, one on each core. Only an album that becomes DSD is converted in one go, on one core.
- **When they're done:** A finished track stays at 100 % until the whole album is ready. Then all its new files get their names and the state Done.
- **Prevent clipping:** When one track would clip, the whole album is converted a second time, and every track is lowered by the same amount. So the tracks keep their loudness compared to each other.
- **Songs of different albums:** A folder with songs from here and there is no album. Each song is converted on its own, and only a song that clips becomes quieter.

# The report

When a job ends, a report opens. Files that failed, were made from a damaged original or were skipped come first, with the reason.

- **Save:** Writes the report as a text file.
- **Open folder:** Opens the folder of the new files. When they lie in several folders, it opens the folder of the first one.
- **Open it again:** Click Report at the right of the line at the bottom. It's there until the next start.
- **One file:** Right-click a file or an album in the list and choose Open folder of the new file (or files).

# Room on the drive

Before a job starts, the converter estimates how much room the new files need. When the drive may not have that much, it asks whether to start anyway.

# From Aulumic

The Tools menus of Aulumic offer Convert to another format. It sends the selected tracks to the converter. A converter window that is open and not busy takes them into its list; otherwise a new window opens. A converter window opened from Aulumic takes Aulumic's look: light or dark, the colour profile, the accent colour, the font and the rounded panes.