"""Offline test against a local original driver, without installing it."""
import hashlib
import sys
import patch_xhci

with open(sys.argv[1], 'rb') as stream:
    source = stream.read()
patched = patch_xhci.transform(source)
assert len(source) == len(patched)
assert sum(x != y for x, y in zip(source, patched)) == 7
assert hashlib.sha256(patched).hexdigest() == patch_xhci.PATCHED
assert patch_xhci.transform(patched, True) == source
for bad in (source[:-1], patched, b''):
    try:
        patch_xhci.transform(bad)
    except ValueError:
        continue
    raise AssertionError('Accepted invalid input')
print('PASS: seven changes, patched driver digest, reversal, invalid input rejection')
