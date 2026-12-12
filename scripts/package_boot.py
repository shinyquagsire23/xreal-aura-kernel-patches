#!/usr/bin/env python3
"""Package a raw arm64 Linux Image into an XREAL Aura (axrpuck) boot_b image
with the stock AVB0 vbmeta footer written at BOTH:
  - page_align(0x1000 + kernel_size)
  - 0x21FD000 (stock's fixed vbmeta offset)

Template 4 KiB boot_img_hdr_v4 header and 4 KiB AVB0 footer are read from a
stock boot_b.img or boot_b.img.gz dump (default: stock_bins/boot_b.img.gz).

Usage: python3 scripts/package_boot.py <Image> <out-boot.img> [stock_boot_b.img[.gz]]
"""
import gzip
import os
import struct
import sys

FIXED_VBMETA = 0x21FD000
TOTAL = 0x21FE000
PAGE = 4096


def page_align(n: int) -> int:
    return (n + PAGE - 1) & ~(PAGE - 1)


def open_maybe_gz(path: str):
    with open(path, "rb") as probe:
        head = probe.read(64)
    if head.startswith(b"version https://git-lfs.github.com/spec/"):
        sys.exit(
            f"ERROR: {path} is an unpulled Git LFS pointer. "
            "Install git-lfs and run: git lfs install && git lfs pull"
        )
    if path.endswith(".gz"):
        return gzip.open(path, "rb")
    return open(path, "rb")


def main() -> None:
    if len(sys.argv) < 3:
        sys.exit(f"Usage: {sys.argv[0]} <Image> <out-boot.img> [stock_boot_b.img[.gz]]")

    image_path, out_path = sys.argv[1], sys.argv[2]
    repo_root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    gz_default = os.path.join(repo_root, "stock_bins", "boot_b.img.gz")
    raw_default = os.path.join(repo_root, "stock_bins", "boot_b.img")
    default_ref = gz_default if os.path.exists(gz_default) else raw_default
    ref_path = sys.argv[3] if len(sys.argv) > 3 else default_ref

    with open_maybe_gz(ref_path) as rf:
        header = bytearray(rf.read(PAGE))
        assert header[:8] == b"ANDROID!", f"{ref_path} is not an Android boot image"
        rf.seek(FIXED_VBMETA)
        vbmeta = rf.read(PAGE)
        assert vbmeta[:4] == b"AVB0", f"No AVB0 footer at 0x{FIXED_VBMETA:x} in {ref_path}"

    with open(image_path, "rb") as kf:
        kern = kf.read()

    struct.pack_into("<I", header, 8, len(kern))  # patch kernel_size in boot_img_hdr_v4

    computed = page_align(PAGE + len(kern))
    assert computed <= FIXED_VBMETA, (
        f"Kernel Image too large ({len(kern)} B > {FIXED_VBMETA - PAGE} B): "
        f"computed vbmeta 0x{computed:x} exceeds fixed slot 0x{FIXED_VBMETA:x}"
    )

    out = bytearray(TOTAL)
    out[:PAGE] = header
    out[PAGE : PAGE + len(kern)] = kern
    out[computed : computed + PAGE] = vbmeta
    out[FIXED_VBMETA : FIXED_VBMETA + PAGE] = vbmeta

    with open(out_path, "wb") as of:
        of.write(out)

    print(
        f"Wrote {out_path}: kernel={len(kern)} B, "
        f"computed_vbmeta=0x{computed:x}, fixed_vbmeta=0x{FIXED_VBMETA:x}, total={len(out)} B"
    )


if __name__ == "__main__":
    main()
