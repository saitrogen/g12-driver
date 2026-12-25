"""Used by tools/voice.sh. Reads sentences from stdin, makes the missing clips, removes the ones not used, and writes the Swift table."""
import hashlib, pathlib, re, subprocess, sys, tempfile
import ptts

MODEL, VOICE = "hf://gradium/phonon-31m-en", "LMDIYE0Oa377Qh6Z"  # Easton
folder, table = pathlib.Path("Resources/Voice"), pathlib.Path("Sources/G12Driver/VoiceClips.swift")
# Only the ends: silence before and after the words.
TRIM = "silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.03,areverse,silenceremove=start_periods=1:start_threshold=-50dB:start_silence=0.12,areverse"
lines, tts, rows = [l.strip() for l in sys.stdin if l.strip()], None, []
folder.mkdir(parents=True, exist_ok=True)
for text in lines:
    name = re.sub(r"[^a-z0-9]+", "-", text.lower())[:28].strip("-") + "-" + hashlib.sha1((VOICE + text).encode()).hexdigest()[:6] + ".m4a"
    out = folder / name
    if not out.exists():
        tts = tts or ptts.TTS(MODEL, lang="en", quant="q8")
        with tempfile.NamedTemporaryFile(suffix=".wav") as w:
            tts.save(w.name, text, voice=VOICE)
            subprocess.run(["ffmpeg", "-nostdin", "-v", "error", "-y", "-i", w.name, "-af", TRIM, "-c:a", "aac", "-b:a", "64k", "-map_metadata", "-1", str(out)], check=True)
    seconds = float(subprocess.run(["ffprobe", "-v", "error", "-show_entries", "format=duration", "-of", "csv=p=0", str(out)], check=True, capture_output=True, text=True).stdout)
    rows.append((text, name, seconds))
for f in folder.glob("*.m4a"):
    if f.name not in {r[1] for r in rows}: f.unlink()
quote = lambda t: '"' + t.replace("\\", "\\\\").replace('"', '\\"') + '"'
table.write_text("/// Made by tools/voice.sh. Do not edit.\nextension VoiceClip {\n    static let all: [String: VoiceClip] = [\n"
    + "".join(f"        {quote(t)}: .init(file: {quote(n)}, seconds: {s:.2f}),\n" for t, n, s in rows) + "    ]\n}\n")
print(f"{len(rows)} clips, {sum(r[2] for r in rows):.0f} s, {sum((folder / r[1]).stat().st_size for r in rows) // 1024} KB")
