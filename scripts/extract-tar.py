#!/usr/bin/env python3
"""extract-tar.py ARCHIVE DEST: unpack a source tarball, refusing absolute or escaping names and anything that is not a file or directory (no links, no devices)."""
import os, sys, tarfile
t = tarfile.open(sys.argv[1])
dest = os.path.realpath(sys.argv[2])
os.makedirs(dest, exist_ok=True)
for m in t:
    p = os.path.realpath(os.path.join(dest, m.name))
    if not (p == dest or p.startswith(dest + os.sep)):
        sys.exit("refusing %r: it leaves the destination" % m.name)
    if not (m.isfile() or m.isdir()):
        sys.exit("refusing %r: not a file or directory" % m.name)
t.extractall(dest)
