# Security

frameforge draws widgets, encodes them with the platform's video encoder and
writes the result where your app asks. It opens no network connections. It
reads only the sound files and assets your compositions name.

A security issue would most likely be a sound file or MP4 that crashes the
decoder or the parser, or a write outside the path you gave. Please report it
privately through
[GitHub security advisories](https://github.com/Emad-Pro/frameforge/security/advisories/new)
rather than in a public issue. You will get an answer within a week.
