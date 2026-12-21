#!/usr/bin/env python3
"""Download Voice Arena's public, non-commercial evaluation set into work/."""

import json
import hashlib
import pathlib

from datasets import Audio, load_dataset


ROOT = pathlib.Path(__file__).resolve().parent.parent
DESTINATION = ROOT / "work" / "voice-arena-public"
AUDIO_DIR = DESTINATION / "audio"


def main() -> None:
    AUDIO_DIR.mkdir(parents=True, exist_ok=True)
    dataset = load_dataset("VoiceArena/Dictation_Dataset", split="test")
    dataset = dataset.cast_column("audio", Audio(decode=False))
    manifest = DESTINATION / "manifest.jsonl"
    clip_hashes = []
    with manifest.open("w", encoding="utf-8") as output:
        for row in dataset:
            audio = row["audio"]
            suffix = pathlib.Path(audio.get("path") or "clip.flac").suffix or ".flac"
            path = AUDIO_DIR / f"{row['id']}{suffix}"
            if audio.get("bytes") is not None:
                path.write_bytes(audio["bytes"])
            elif audio.get("path"):
                source = pathlib.Path(audio["path"])
                path.write_bytes(source.read_bytes())
            else:
                raise RuntimeError(f"No audio data for {row['id']}")
            digest = hashlib.sha256(path.read_bytes()).hexdigest()
            clip_hashes.append({"id": row["id"], "sha256": digest})
            output.write(
                json.dumps(
                    {
                        "id": row["id"],
                        "audio": str(path.resolve()),
                        "spoken_text": row["spoken_text"],
                        "intended_text": row["intended_text"],
                        "domain": row["domain"],
                        "speaker_id": row["speaker_id"],
                        "audio_sha256": digest,
                    },
                    ensure_ascii=False,
                )
                + "\n"
            )
    metadata = {
        "dataset": "VoiceArena/Dictation_Dataset",
        "dataset_fingerprint": dataset._fingerprint,
        "row_count": len(dataset),
        "official_public_score_count_reported": 150,
        "status": "unmatched diagnostic until scored ID manifest is confirmed",
        "clips": clip_hashes,
    }
    (DESTINATION / "metadata.json").write_text(
        json.dumps(metadata, indent=2, ensure_ascii=False) + "\n", encoding="utf-8")
    print(manifest)
    if len(dataset) != 151:
        raise RuntimeError(f"Expected the downloadable diagnostic to contain 151 rows, found {len(dataset)}")


if __name__ == "__main__":
    main()
