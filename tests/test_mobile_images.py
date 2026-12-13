import base64
from pathlib import Path

from rbit.cli import MOBILE_IMAGE_MAX_BYTES, _save_mobile_images

PNG = base64.b64encode(b"\x89PNG fake").decode("ascii")


def test_saves_image_under_workspace_attachments(tmp_path: Path) -> None:
    saved, error = _save_mobile_images(tmp_path, [{"mime": "image/png", "data": PNG}])
    assert error is None
    assert len(saved) == 1 and saved[0].startswith(".rbit/attachments/") and saved[0].endswith(".png")
    assert (tmp_path / saved[0]).read_bytes() == b"\x89PNG fake"


def test_rejects_unknown_mime_type(tmp_path: Path) -> None:
    saved, error = _save_mobile_images(tmp_path, [{"mime": "text/html", "data": PNG}])
    assert saved == [] and error == "unsupported image type"


def test_rejects_bad_base64_and_oversized_images(tmp_path: Path) -> None:
    assert _save_mobile_images(tmp_path, [{"mime": "image/png", "data": "!!not base64"}])[1] == "image is not valid base64"
    huge = base64.b64encode(b"x" * (MOBILE_IMAGE_MAX_BYTES + 1)).decode("ascii")
    assert _save_mobile_images(tmp_path, [{"mime": "image/png", "data": huge}])[1] == "image is empty or larger than 5 MB"
