"""Collect only the assets and modules used by MLX-Whisper transcription."""

from PyInstaller.utils.hooks import collect_data_files


datas = collect_data_files(
    "mlx_whisper",
    includes=["assets/*.npz", "assets/*.tiktoken"],
)

hiddenimports = [
    "mlx_whisper.audio",
    "mlx_whisper.decoding",
    "mlx_whisper.load_models",
    "mlx_whisper.timing",
    "mlx_whisper.tokenizer",
    "mlx_whisper.transcribe",
    "mlx_whisper.whisper",
]

excludedimports = ["mlx_whisper.torch_whisper", "torch"]
