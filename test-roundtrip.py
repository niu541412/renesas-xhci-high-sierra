"""Offline test against a local original driver, without installing it."""
import hashlib
import sys
import p05

with open(sys.argv[1], 'rb') as stream:
    source = stream.read()
patched = p05.transform(source)
assert len(source) == len(patched)
assert sum(x != y for x, y in zip(source, patched)) == 7
assert hashlib.sha256(patched).hexdigest() == p05.PATCHED
assert p05.transform(patched, True) == source
for bad in (source[:-1], patched, b''):
    try:
        p05.transform(bad)
    except ValueError:
        continue
    raise AssertionError('Accepted invalid input')
print('PASS: seven changes, P05 digest, reversal, invalid input rejection')
