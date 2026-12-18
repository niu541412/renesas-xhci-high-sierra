#!/usr/bin/env python
"""Apply or reverse the Renesas 1912:0015 AppleUSBXHCI fix for macOS 10.13.6 (17G14042) offline."""
from __future__ import print_function
import argparse
import hashlib
import os

ORIGINAL = 'e55a67af70dabd133c501de1d67067c1eefa923cce8db6a9bf9d81bfb5801858'
PATCHED = '6b1b96e5f01b48372f56398c5d3f5ba163b6532393ff92784a013ab4e3584d9c'

# File offsets (zero-based) and original bytes in AppleUSBXHCIRequest::prepare.
# Five target fields (bit 22) and two immediate arguments to addTD.
EDITS = ((0x0e83, 0x40), (0x1074, 0x40), (0x1347, 0x40),
         (0x147d, 1), (0x14fa, 1), (0x153a, 0x40), (0x158f, 0x40))


def transform(data, reverse=False):
    source, target = (PATCHED, ORIGINAL) if reverse else (ORIGINAL, PATCHED)
    if hashlib.sha256(data).hexdigest() != source:
        raise ValueError('Wrong input SHA-256. Only build 17G14042 is supported.')
    out = bytearray(data)
    for offset, old in EDITS:
        if out[offset] != (0 if reverse else old):
            raise ValueError('Unexpected byte at %#x' % offset)
        out[offset] = old if reverse else 0
    if hashlib.sha256(out).hexdigest() != target:
        raise ValueError('Unexpected output SHA-256')
    return bytes(out)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--reverse', action='store_true', help='recover original bytes from a patched AppleUSBXHCI file')
    parser.add_argument('source')
    parser.add_argument('output', help='new file, never overwritten')
    args = parser.parse_args()
    with open(args.source, 'rb') as stream:
        result = transform(stream.read(), args.reverse)
    fd = os.open(args.output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    with os.fdopen(fd, 'wb') as stream:
        stream.write(result)
    print(hashlib.sha256(result).hexdigest(), args.output)


if __name__ == '__main__':
    main()
