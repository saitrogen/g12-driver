# Tutorial: required behavior

1. It opens by itself once, at the first start that is not a restart after a crash. Later: menu bar, Tutorial…, or Settings, General.
2. Ten lessons. Each is a short film, and most have one action to try. Each lesson can be started alone, and the window can be closed at any time.
3. The films use the person's own settings. A lesson about a button shows where that button is. If no button has the action, the lesson says how to add it, and there is nothing to try.
4. Ink, clean shapes and the wheel in the films come from `G12Core`, so they do what the driver does.
5. After a film, the tutorial waits for the action, then goes on. Without a working tablet, or with nothing to try, it goes on after 1 s.
6. "Done" comes only from real driver events: a short press is no hold, a wheel without a choice is no choice, a circle without a hold is no clean shape.
7. The tutorial never changes what the pen does. The one exception: while it is open, the Buttons tab does not catch the tablet buttons.
8. No CPU use at the end of a film, while the window is hidden, and after it is closed. With "Reduce motion" on, films do not start by themselves.
9. In the open window, the picture and the text move with the film, and they follow the slider while the film is paused. Check this in the live window: `tools/films.sh` draws each picture new and cannot show this fault.

Code: `Film.swift` (script and playback), `FilmStage.swift` (picture), `Lessons.swift` (the lessons), `Tutorial.swift` (window and player).
Look at it without the tablet: `G12Driver --tutorial`, or `tools/films.sh` for videos.
