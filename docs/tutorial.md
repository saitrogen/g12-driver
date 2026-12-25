# Tutorial: required behavior

1. It opens by itself once, at the first start that is not a restart after a crash. Later: menu bar, Tutorial…, or Settings, General.
2. Ten lessons, then Free Practice. Each lesson is a short film with a practice page beside it (`docs/practice.md`), and most have steps to do. Each lesson can be started alone, and the window can be closed at any time.
3. The films use the person's own settings. A lesson about a button shows where that button is. If no button has the action, the lesson says how to add it, and there is nothing to try.
4. Ink, clean shapes and the wheel in the films come from `G12Core`, so they do what the driver does. The wheel has the person's own groups and button.
5. With a working tablet, the tutorial stays at the lesson until the person presses Next. Without one, it goes on 1 s after each film.
6. A tick comes only from real driver events: a short press is no hold, a wheel without a choice is no choice, a circle without a hold is no clean shape.
7. The tutorial never changes what the pen does. The one exception: while it is open, the Buttons tab does not catch the tablet buttons. Shortcuts from the tablet stop at its window.
8. No CPU use at the end of a film, while the window is hidden, and after it is closed. With "Reduce motion" on, films do not start by themselves.
9. In the open window, the picture and the text move with the film, and they follow the slider while the film is paused. Check this in the live window: `tools/films.sh` draws each picture new and cannot show this fault.
10. A voice speaks each caption. It starts with its caption, no sentence is cut off or covers another one, and the film waits for it.
11. The voice stops at once on pause, on a move of the slider, on a change of lesson, and when the window is hidden or closed. Play starts it again at the same place, also in the middle of a sentence.
12. The speaker button turns the voice off and on. The app remembers it. The captions are always there, and the film has the same length without the voice.
13. Where a caption has the person's own buttons or groups in it, the voice says "the button shown here", so each possible sentence has a clip. The clips are in the app: no speech model, no internet.

Voice: `tools/voice.sh` makes the clips in `Resources/Voice` and the table `VoiceClips.swift`. Run it after each change of a caption or a step.
Code: `Film.swift` (script and playback), `FilmStage.swift` (picture), `Lessons.swift` (the films), `PracticePlan.swift` (the steps and hints), `PracticePage.swift` (the page), `Tutorial.swift` (window and player).
Look at it without the tablet: `G12Driver --tutorial`, or `tools/films.sh` for videos.
