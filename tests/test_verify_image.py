from __future__ import annotations

import gzip
import importlib.util
import struct
import tempfile
import unittest
import uuid
import zlib
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
MODULE_PATH = ROOT / "scripts" / "verify_image.py"
SPEC = importlib.util.spec_from_file_location("verify_image", MODULE_PATH)
verify_image = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(verify_image)


def build_fixture(total_sectors: int = 20480) -> bytes:
    sector_size = 512
    image = bytearray(total_sectors * sector_size)
    image[510:512] = b"\x55\xaa"

    entries = bytearray(128 * 128)
    partitions = [
        ("A51ESP", 2048, 4095, "c12a7328-f81f-11d2-ba4b-00a0c93ec93b"),
        ("super", 4096, 8191, "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"),
        ("metadata", 8192, 8255, "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"),
        ("misc", 8256, 8319, "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"),
        ("userdata", 8320, total_sectors - 34, "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7"),
    ]
    for index, (name, first_lba, last_lba, type_guid) in enumerate(partitions):
        offset = index * 128
        entries[offset : offset + 16] = uuid.UUID(type_guid).bytes_le
        entries[offset + 16 : offset + 32] = uuid.uuid4().bytes_le
        struct.pack_into("<Q", entries, offset + 32, first_lba)
        struct.pack_into("<Q", entries, offset + 40, last_lba)
        name_bytes = name.encode("utf-16-le")
        entries[offset + 56 : offset + 56 + len(name_bytes)] = name_bytes

    image[1024 : 1024 + len(entries)] = entries
    header = bytearray(92)
    header[0:8] = b"EFI PART"
    struct.pack_into("<I", header, 8, 0x00010000)
    struct.pack_into("<I", header, 12, len(header))
    struct.pack_into("<Q", header, 24, 1)
    struct.pack_into("<Q", header, 32, total_sectors - 1)
    struct.pack_into("<Q", header, 40, 34)
    struct.pack_into("<Q", header, 48, total_sectors - 34)
    header[56:72] = uuid.uuid4().bytes_le
    struct.pack_into("<Q", header, 72, 2)
    struct.pack_into("<I", header, 80, 128)
    struct.pack_into("<I", header, 84, 128)
    struct.pack_into("<I", header, 88, zlib.crc32(entries) & 0xFFFFFFFF)
    struct.pack_into("<I", header, 16, 0)
    struct.pack_into("<I", header, 16, zlib.crc32(header) & 0xFFFFFFFF)
    image[512 : 512 + len(header)] = header
    return bytes(image)


class VerifyImageTests(unittest.TestCase):
    def test_parses_raw_and_gzip_gpt(self) -> None:
        fixture = build_fixture()
        with tempfile.TemporaryDirectory() as temp_dir:
            raw_path = Path(temp_dir) / "fixture.img"
            gzip_path = Path(temp_dir) / "fixture.img.gz"
            raw_path.write_bytes(fixture)
            with gzip.open(gzip_path, "wb") as stream:
                stream.write(fixture)

            for path in (raw_path, gzip_path):
                result = verify_image.parse_gpt(path)
                self.assertEqual(result["logical_image_bytes"], len(fixture))
                self.assertEqual(
                    [item["name"] for item in result["partitions"]],
                    ["A51ESP", "super", "metadata", "misc", "userdata"],
                )

    def test_rejects_corrupt_entry_crc(self) -> None:
        fixture = bytearray(build_fixture())
        fixture[1100] ^= 0xFF
        with tempfile.TemporaryDirectory() as temp_dir:
            path = Path(temp_dir) / "corrupt.img"
            path.write_bytes(fixture)
            with self.assertRaises(verify_image.VerificationError):
                verify_image.parse_gpt(path)

    def test_profile_partition_check(self) -> None:
        profile = ROOT / "profiles" / "xiaomi-book-s-a51.json"
        names = verify_image.load_expected_names(profile)
        self.assertEqual(
            names,
            ["A51ESP", "super", "metadata", "misc", "userdata"],
        )


if __name__ == "__main__":
    unittest.main()

