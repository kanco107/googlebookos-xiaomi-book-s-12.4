#!/usr/bin/env python3
"""Read-only GPT verifier for raw and gzip-compressed disk images."""

from __future__ import annotations

import argparse
import gzip
import hashlib
import json
import struct
import sys
import uuid
import zlib
from pathlib import Path
from typing import BinaryIO


GPT_HEADER_OFFSET = 512
GPT_SIGNATURE = b"EFI PART"


class VerificationError(RuntimeError):
    pass


def open_image(path: Path) -> BinaryIO:
    with path.open("rb") as probe:
        is_gzip = probe.read(2) == b"\x1f\x8b"
    if is_gzip:
        return gzip.open(path, "rb")
    return path.open("rb")


def read_exact(stream: BinaryIO, count: int, context: str) -> bytes:
    data = stream.read(count)
    if len(data) != count:
        raise VerificationError(
            f"{context}: expected {count} bytes, received {len(data)}"
        )
    return data


def crc32(data: bytes) -> int:
    return zlib.crc32(data) & 0xFFFFFFFF


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(4 * 1024 * 1024), b""):
            digest.update(chunk)
    return digest.hexdigest()


def parse_gpt(path: Path) -> dict:
    with open_image(path) as stream:
        prefix = read_exact(stream, 1024, "MBR and primary GPT header")

        if prefix[510:512] != b"\x55\xaa":
            raise VerificationError("Missing protective MBR 0x55AA signature")

        header = prefix[GPT_HEADER_OFFSET:]
        if header[:8] != GPT_SIGNATURE:
            raise VerificationError("Missing primary GPT 'EFI PART' signature")

        header_size = struct.unpack_from("<I", header, 12)[0]
        if not 92 <= header_size <= 512:
            raise VerificationError(f"Invalid GPT header size: {header_size}")

        expected_header_crc = struct.unpack_from("<I", header, 16)[0]
        crc_header = bytearray(header[:header_size])
        crc_header[16:20] = b"\x00\x00\x00\x00"
        actual_header_crc = crc32(crc_header)
        if actual_header_crc != expected_header_crc:
            raise VerificationError(
                "Primary GPT header CRC32 mismatch: "
                f"{actual_header_crc:08x} != {expected_header_crc:08x}"
            )

        current_lba = struct.unpack_from("<Q", header, 24)[0]
        backup_lba = struct.unpack_from("<Q", header, 32)[0]
        first_usable_lba = struct.unpack_from("<Q", header, 40)[0]
        last_usable_lba = struct.unpack_from("<Q", header, 48)[0]
        disk_guid = str(uuid.UUID(bytes_le=header[56:72]))
        entries_lba = struct.unpack_from("<Q", header, 72)[0]
        entry_count = struct.unpack_from("<I", header, 80)[0]
        entry_size = struct.unpack_from("<I", header, 84)[0]
        expected_entries_crc = struct.unpack_from("<I", header, 88)[0]

        if current_lba != 1:
            raise VerificationError(f"Unexpected primary GPT LBA: {current_lba}")
        if backup_lba <= last_usable_lba:
            raise VerificationError("Backup GPT LBA does not follow usable area")
        if not (2 <= entries_lba <= 33):
            raise VerificationError(f"Unexpected GPT entry array LBA: {entries_lba}")
        if not 128 <= entry_size <= 4096 or entry_size % 128:
            raise VerificationError(f"Invalid GPT entry size: {entry_size}")
        if not 1 <= entry_count <= 16384:
            raise VerificationError(f"Invalid GPT entry count: {entry_count}")

        entries_offset = entries_lba * 512
        entries_bytes = entry_count * entry_size
        if entries_offset < 1024:
            raise VerificationError("GPT entry array precedes the primary header")

        if entries_offset > 1024:
            read_exact(
                stream,
                entries_offset - 1024,
                "gap before GPT partition entry array",
            )
        table = read_exact(stream, entries_bytes, "GPT partition entry array")
        actual_entries_crc = crc32(table)
        if actual_entries_crc != expected_entries_crc:
            raise VerificationError(
                "GPT partition entry CRC32 mismatch: "
                f"{actual_entries_crc:08x} != {expected_entries_crc:08x}"
            )

    partitions = []
    names: dict[str, int] = {}
    for index in range(entry_count):
        offset = index * entry_size
        entry = table[offset : offset + entry_size]
        type_guid = uuid.UUID(bytes_le=entry[0:16])
        if type_guid.int == 0:
            continue

        name = entry[56:128].decode("utf-16-le", errors="replace").rstrip("\x00")
        names[name] = names.get(name, 0) + 1
        first_lba = struct.unpack_from("<Q", entry, 32)[0]
        last_lba = struct.unpack_from("<Q", entry, 40)[0]
        if first_lba > last_lba:
            raise VerificationError(f"Partition {index + 1} has inverted LBA range")

        partitions.append(
            {
                "index": index + 1,
                "name": name,
                "type_guid": str(type_guid),
                "partition_guid": str(uuid.UUID(bytes_le=entry[16:32])),
                "first_lba": first_lba,
                "last_lba": last_lba,
                "offset_bytes": first_lba * 512,
                "size_bytes": (last_lba - first_lba + 1) * 512,
                "attributes": struct.unpack_from("<Q", entry, 48)[0],
            }
        )

    duplicates = sorted(name for name, count in names.items() if count > 1)
    if duplicates:
        raise VerificationError(
            "Duplicate GPT partition names: " + ", ".join(duplicates)
        )

    return {
        "source": str(path.resolve()),
        "logical_image_bytes": (backup_lba + 1) * 512,
        "logical_sector_size": 512,
        "disk_guid": disk_guid,
        "primary_header_crc32": f"{expected_header_crc:08x}",
        "entry_array_crc32": f"{expected_entries_crc:08x}",
        "first_usable_lba": first_usable_lba,
        "last_usable_lba": last_usable_lba,
        "partitions": partitions,
    }


def load_expected_names(profile_path: Path | None) -> list[str]:
    if profile_path is None:
        return []
    profile = json.loads(profile_path.read_text(encoding="utf-8"))
    names = profile.get("partitions", {}).get("required")
    if not isinstance(names, list) or not all(isinstance(item, str) for item in names):
        raise VerificationError("Profile partitions.required must be a string array")
    return names


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        description="Verify a raw or gzip-compressed GPT disk image without writing it."
    )
    parser.add_argument("image", type=Path, help="Path to .img or .img.gz")
    parser.add_argument("--profile", type=Path, help="Device profile JSON")
    parser.add_argument("--sha256", help="Expected SHA-256 of the image file")
    parser.add_argument("--json", action="store_true", help="Emit JSON only")
    args = parser.parse_args(argv)

    try:
        if not args.image.is_file():
            raise VerificationError(f"Image does not exist: {args.image}")

        result = parse_gpt(args.image)
        result["file_sha256"] = sha256_file(args.image)
        if args.sha256 and result["file_sha256"].lower() != args.sha256.lower():
            raise VerificationError(
                "Image SHA-256 mismatch: "
                f"{result['file_sha256']} != {args.sha256}"
            )

        expected_names = load_expected_names(args.profile)
        actual_names = {item["name"] for item in result["partitions"]}
        missing = [name for name in expected_names if name not in actual_names]
        result["profile"] = str(args.profile.resolve()) if args.profile else None
        result["required_partitions"] = expected_names
        result["missing_required_partitions"] = missing
        if missing:
            raise VerificationError(
                "Image is missing required partitions: " + ", ".join(missing)
            )
        result["valid"] = True
    except (OSError, ValueError, VerificationError) as error:
        result = {
            "valid": False,
            "source": str(args.image),
            "error": str(error),
        }

    if args.json:
        print(json.dumps(result, indent=2, ensure_ascii=False))
    elif result["valid"]:
        print(f"PASS: {result['source']}")
        print(f"Logical size: {result['logical_image_bytes']} bytes")
        print(f"SHA-256: {result['file_sha256']}")
        print("Partitions:")
        for item in result["partitions"]:
            print(
                f"  {item['index']:>2} {item['name']:<28} "
                f"{item['size_bytes']:>12} bytes @ {item['offset_bytes']}"
            )
        if result["required_partitions"]:
            print(
                "Required partitions: "
                + ", ".join(result["required_partitions"])
                + " (all present)"
            )
    else:
        print(f"FAIL: {result['error']}", file=sys.stderr)

    return 0 if result["valid"] else 1


if __name__ == "__main__":
    raise SystemExit(main())

