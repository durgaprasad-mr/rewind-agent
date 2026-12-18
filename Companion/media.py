"""Run built-in image and video workflows on a local ComfyUI server."""
from contextlib import closing
from http import HTTPStatus
from http.client import HTTPConnection, HTTPException
import json
from urllib.parse import urlencode


class MediaError(Exception):
    def __init__(self, message, status=HTTPStatus.BAD_GATEWAY):
        super().__init__(message)
        self.status = status


CHECKPOINT = ("CheckpointLoaderSimple", "ckpt_name")
VIDEO_MODEL = "wan2.1_t2v_1.3B_fp16.safetensors"
VIDEO_ENCODER = "umt5_xxl_fp8_e4m3fn_scaled.safetensors"
VIDEO_VAE = "wan_2.1_vae.safetensors"
VIDEO_NODES = {
    "UNETLoader": ("unet_name", VIDEO_MODEL),
    "CLIPLoader": ("clip_name", VIDEO_ENCODER),
    "VAELoader": ("vae_name", VIDEO_VAE),
}
# Every node class build_workflow() puts in the video graph, in graph order.
# capabilities() must check all of them: a missing node otherwise surfaces
# only as a failed submission instead of a readiness message.
VIDEO_REQUIRED_NODES = (
    "UNETLoader",
    "ModelSamplingSD3",
    "CLIPLoader",
    "VAELoader",
    "EmptyHunyuanLatentVideo",
    "CLIPTextEncode",
    "KSampler",
    "VAEDecode",
    "CreateVideo",
    "SaveVideo",
)
MAX_MEDIA_BYTES = 64 * 1024 * 1024


def exchange(port, route, payload=None, max_bytes=4 * 1024 * 1024):
    method = "GET" if payload is None else "POST"
    data = None if payload is None else json.dumps(payload).encode()
    try:
        with closing(HTTPConnection("127.0.0.1", port, timeout=10)) as connection:
            connection.request(method, route, body=data, headers={"Content-Type": "application/json"})
            response = connection.getresponse()
            result = response.read(max_bytes + 1)
            if response.status != 200:
                raise MediaError(
                    "ComfyUI rejected the request. Check that it is up to date and the required models are installed."
                )
            if len(result) > max_bytes:
                raise MediaError("The ComfyUI response exceeds the local size limit.")
            return result
    except (OSError, HTTPException) as error:
        raise MediaError("Start ComfyUI on this computer, then refresh Media Studio.", HTTPStatus.SERVICE_UNAVAILABLE) from error


def comfy(port, route, payload=None):
    data = exchange(port, route, payload)
    try:
        result = json.loads(data)
    except (ValueError, UnicodeError) as error:
        raise MediaError("ComfyUI returned invalid JSON.") from error
    if not isinstance(result, dict):
        raise MediaError("ComfyUI returned an unexpected response.")
    return result


def options(port, node, field):
    schema = comfy(port, "/object_info/" + node).get(node, {}).get("input", {})
    inputs = schema.get("required", {}).get(field, [])
    return inputs[0] if inputs and isinstance(inputs[0], list) else []


def capabilities(port):
    images = options(port, *CHECKPOINT)
    missing = [
        filename for node, (field, filename) in VIDEO_NODES.items()
        if filename not in options(port, node, field)
    ]
    missing += [
        node for node in VIDEO_REQUIRED_NODES
        if not comfy(port, "/object_info/" + node).get(node)
    ]
    # A missing loader also hides its model file; report each item once.
    missing = list(dict.fromkeys(missing))
    return {"checkpoints": [name for name in images if isinstance(name, str)], "video_missing": missing}


def build_workflow(kind, prompt, model, seed, aspect, run_id):
    if kind not in ("image", "video"):
        raise MediaError("Choose image or video.", HTTPStatus.BAD_REQUEST)
    if not isinstance(prompt, str) or not prompt.strip() or len(prompt) > 1500:
        raise MediaError("Enter a generation prompt of up to 1,500 characters.", HTTPStatus.BAD_REQUEST)
    if not isinstance(aspect, str) or aspect not in ("wide", "square", "portrait"):
        raise MediaError("Choose a valid aspect ratio.", HTTPStatus.BAD_REQUEST)
    prefix = "rewind/" + run_id
    graph = {}

    def node(name, kind, **inputs):
        graph[name] = {"class_type": kind, "inputs": inputs}
        return [name, 0]

    if kind == "image":
        width, height = {"wide": (1024, 576), "square": (768, 768), "portrait": (576, 1024)}[aspect]
        diffusion = node("1", "CheckpointLoaderSimple", ckpt_name=model)
        clip, vae = ["1", 1], ["1", 2]
        latent = node("2", "EmptyLatentImage", width=width, height=height, batch_size=1)
        sampler, scheduler, steps, cfg = "euler", "normal", 24, 7
    else:
        width, height = {"wide": (832, 480), "square": (480, 480), "portrait": (480, 832)}[aspect]
        loader = node("1", "UNETLoader", unet_name=VIDEO_MODEL, weight_dtype="default")
        diffusion = node("10", "ModelSamplingSD3", model=loader, shift=8)
        clip = node("8", "CLIPLoader", clip_name=VIDEO_ENCODER, type="wan", device="default")
        vae = node("9", "VAELoader", vae_name=VIDEO_VAE)
        latent = node("2", "EmptyHunyuanLatentVideo", width=width, height=height, length=33, batch_size=1)
        sampler, scheduler, steps, cfg = "uni_pc", "simple", 30, 6
    positive = node("3", "CLIPTextEncode", clip=clip, text=prompt.strip())
    negative = node("4", "CLIPTextEncode", clip=clip, text="blurry, low quality, watermark, subtitles")
    sample = node("5", "KSampler", model=diffusion, positive=positive, negative=negative, latent_image=latent,
                  seed=seed, steps=steps, cfg=cfg, sampler_name=sampler, scheduler=scheduler, denoise=1)
    frames = node("6", "VAEDecode", samples=sample, vae=vae)
    if kind == "image":
        node("7", "SaveImage", images=frames, filename_prefix=prefix)
    else:
        video = node("11", "CreateVideo", images=frames, fps=16)
        node("7", "SaveVideo", video=video, filename_prefix=prefix, format="mp4")
    return graph


def submit(port, graph):
    from uuid import UUID
    response = comfy(port, "/prompt", {"prompt": graph})
    try:
        return str(UUID(response.get("prompt_id", "")))
    except (ValueError, AttributeError, TypeError) as error:
        raise MediaError("ComfyUI did not return a job ID.") from error


def _queue_state(port, prompt_id):
    """Return 'rendering', 'queued', or None for a ComfyUI prompt id."""
    queue = comfy(port, "/queue")
    for key, state in (("queue_running", "rendering"), ("queue_pending", "queued")):
        if any(isinstance(item, list) and len(item) > 1 and item[1] == prompt_id for item in queue.get(key, [])):
            return state
    return None


def cancel_queued(port, prompt_id):
    """Remove one pending job from ComfyUI's queue.

    Returns "cancelled" when the job is no longer queued, "running" when it
    already started, and "finished" when ComfyUI has a history entry for it.
    Only the named job is deleted; the global interrupt is never used, so
    unrelated work in ComfyUI is untouched.
    """
    state = _queue_state(port, prompt_id)
    if state == "rendering":
        return "running"
    if state == "queued":
        comfy(port, "/queue", {"delete": [prompt_id]})
        # The job may have started or finished while the delete was in flight.
        state = _queue_state(port, prompt_id)
        if state == "rendering":
            return "running"
        if state == "queued":
            raise MediaError("ComfyUI did not remove the queued job. Try again.")
    if comfy(port, "/history/" + prompt_id).get(prompt_id):
        return "finished"
    return "cancelled"


def job_status(port, row):
    if row["output"]:
        return {"status": "complete", "output": row["output"]}
    prompt_id = row["backend_id"]
    history = comfy(port, "/history/" + prompt_id).get(prompt_id)
    if isinstance(history, dict):
        status = history.get("status") or {}
        if status.get("status_str") == "error":
            return {"status": "failed", "message": "ComfyUI reported a generation error. Check its console for details."}
        if status.get("completed"):
            node = (history.get("outputs") or {}).get("7", {})
            suffix = ".png" if row["kind"] == "image" else ".mp4"
            for group in ("images", "gifs", "videos"):
                for output in node.get(group, []):
                    filename = output.get("filename") if isinstance(output, dict) else None
                    if (
                        isinstance(filename, str) and filename.startswith(row["id"] + "_")
                        and filename.endswith(suffix) and "/" not in filename and "\\" not in filename
                        and output.get("subfolder") == "rewind" and output.get("type") == "output"
                    ):
                        return {"status": "complete", "output": filename}
            return {"status": "failed", "message": "The render finished without a compatible output."}
    state = _queue_state(port, prompt_id)
    if state:
        return {"status": state}
    # A job can leave the queue between reading history and reading the queue.
    if history is None and prompt_id in comfy(port, "/history/" + prompt_id):
        return {"status": "rendering"}
    return {"status": "unavailable", "message": "The job is absent from the ComfyUI queue and history."}


def result_bytes(port, filename, kind):
    query = urlencode({"filename": filename, "subfolder": "rewind", "type": "output"})
    result = exchange(port, "/view?" + query, max_bytes=MAX_MEDIA_BYTES)
    valid = result.startswith(b"\x89PNG\r\n\x1a\n") if kind == "image" else result[4:8] == b"ftyp"
    if not valid:
        raise MediaError("ComfyUI did not return the expected media format.")
    return result
