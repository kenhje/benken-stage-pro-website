BENKEN EXPORT FOR REAPER — V7
=============================

Exports a REAPER song project to a .benken file: one audio stem per bus, the song regions
(Intro, Verse, Chorus …), the tempo map and the time signature. Import it in BenKen Stage Pro
and the song is ready with sections that follow the music.

Requires REAPER 7. No SWS or other extensions are needed.

FILES
  BenKen_Export_V7.lua           exports every top-level track (up to 16)
  BenKen_Export_Selected_V7.lua  exports only the selected top-level tracks (for quick updates)
  BenKen-Template.RPP            the BenKen template: six folders and example song regions

INSTALL
1. Put both .lua files in the same folder (for example REAPER's Scripts folder).
2. In REAPER: Actions > Show action list > New action > Load ReaScript, and choose
   BenKen_Export_V7.lua. Do the same for BenKen_Export_Selected_V7.lua.
3. Give the actions a toolbar button or a shortcut if you like.

SET UP A SONG
- One REAPER project per song. Start from BenKen-Template.RPP: copy it to REAPER's
  ProjectTemplates folder and choose File > Project templates. It has six folders
  (Click, Cue, Bass, Drums, Tracks, Melody) and example regions. Add, rename or remove
  top-level folders as you like (up to 16).
- Each top-level track (or folder) becomes one audio track in BenKen. Up to 16.
  Name them as you like, for example Click, Cue, Drums, Bass, Guitars, Keys, Vocals, Tracks.
  Put more tracks inside folders; a folder is exported as one stem with everything in it.
  Empty top-level tracks are skipped. Each name must be different.
  A track named Click is used as the click, Cue as the cue track.
- Add regions for the song parts: Intro, Verse 1, Chorus, Bridge, Solo, Outro …
  Regions must not overlap. The song ends at the end of the last region.
- Tempo and time-signature changes in the project are exported too.
- Save the project before the first export.

EXPORT
1. Stop playback. Project playrate must be 1.0.
2. Run "BenKen_Export_V7". Choose where to save the .benken file
   (a cloud folder such as iCloud Drive makes it easy to reach on the iPad).
3. Choose MP3 or WAV, 1 (mono) or 2 (stereo), and Audio YES or NO.
   NO exports only regions, tempo and time signatures, and keeps the audio already in BenKen.
4. Save the REAPER project afterwards so it remembers its link to the BenKen song.

To update only one part (for example a new guitar sound), select that track and run
"BenKen_Export_Selected_V7". The other tracks in BenKen are kept.

IMPORT IN BENKEN
Settings > Songs & setlists > Import songs & projects > Import / update from REAPER.
Choose the .benken file. Add it as a new song, or update an existing song.

Help and tutorials: https://benkenstagepro.com
Support: support@benkenstagepro.com
