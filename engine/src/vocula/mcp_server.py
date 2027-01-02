"""MCP tools so Claude Code can narrate videos in a voice recorded with Vocula."""

import json
from functools import partial
from pathlib import Path

import anyio
from mcp.server.fastmcp import Context, FastMCP

from . import client

mcp = FastMCP("vocula")


async def _call(method: str, path: str, payload: dict | None = None):
    # Generation takes minutes; run it off the event loop so the MCP connection stays alive.
    return await anyio.to_thread.run_sync(partial(client.call, method, path, payload))


@mcp.tool()
async def list_voices() -> list[dict]:
    """List recorded voices, whether each is ready to speak, and the model chosen for it (none: the default)."""
    voices = await _call("GET", "/voices")
    return [
        {
            "name": v["name"],
            "ready": v["ready"],
            "takes": len(v["takes"]),
            "clean_seconds": v["clean_seconds"],
            "model": v["model"],
        }
        for v in voices
    ]


@mcp.tool()
async def list_models() -> list[dict]:
    """List speech models. Only an installed one can speak: the person gets others in Vocula on the Mac, under Models."""
    return await _call("GET", "/models")


@mcp.tool()
async def speak(
    text: str,
    voice: str,
    out_path: str = "",
    model: str = "",
    style: str = "",
    overwrite: bool = False,
) -> dict:
    """Generate one WAV of `text` in a recorded voice.

    out_path must be an absolute .wav path; leave empty to use Vocula's output folder.
    model is for this request only, and has to be installed; leave empty for the model chosen for the voice.
    style is optional delivery direction such as "calm, slightly slower".
    Returns the file path, its duration in seconds and per-sentence timings, and a note if
    another model than the chosen one had to speak.
    """
    payload = {
        "text": text,
        "voice": voice,
        "out_path": out_path,
        "model": model,
        "style": style,
        "overwrite": overwrite,
    }
    return await _call("POST", "/speak", payload)


@mcp.tool()
async def narrate(
    lines: list[str],
    voice: str,
    out_dir: str,
    ctx: Context,
    model: str = "",
    style: str = "",
    gap_seconds: float = 0.4,
    overwrite: bool = False,
) -> dict:
    """Generate one WAV per scene line for a video, plus a manifest.json with timings.

    out_dir must be absolute. Files are 001.wav, 002.wav, ... and `start` is each line's
    offset on a timeline with gap_seconds between lines.
    model is for this request only; leave empty for the model chosen for the voice.
    """
    folder = Path(out_dir).expanduser()
    if not folder.is_absolute():
        raise ValueError("out_dir must be an absolute path.")
    manifest = folder / "manifest.json"
    if manifest.exists() and not overwrite:
        raise ValueError(f"{manifest} already exists. Pass overwrite to replace this narration.")
    scenes, start, note = [], 0.0, None
    for number, line in enumerate(lines, 1):
        # Progress keeps the client from timing out a long narration.
        await ctx.report_progress(number - 1, len(lines))
        result = await speak(line, voice, str(folder / f"{number:03d}.wav"), model, style, overwrite)
        scenes.append(
            {"text": line, "path": result["path"], "start": round(start, 3), "duration": result["duration"]}
        )
        start += result["duration"] + gap_seconds
        note = result.get("note")
    summary = {"total_seconds": round(max(start - gap_seconds, 0), 3), "scenes": scenes}
    if note:
        summary["note"] = note
    manifest.parent.mkdir(parents=True, exist_ok=True)
    manifest.write_text(json.dumps(summary, ensure_ascii=False, indent=2))
    return {**summary, "manifest": str(manifest)}


def main() -> None:
    mcp.run()


if __name__ == "__main__":
    main()
