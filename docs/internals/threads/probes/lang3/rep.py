#!/usr/bin/env python3
# rep.py FILE START END PART : replace the lines from the first line that starts with START (inclusive)
# up to the first later line that starts with END (exclusive; "EOF" = end of file) with PART's content.
import sys
path, start, end, part = sys.argv[1:5]
lines = open(path, encoding='utf-8').read().split('\n')
a = [i for i, l in enumerate(lines) if l.startswith(start)]
if len(a) != 1:
    sys.exit('START matches %d lines: %r' % (len(a), start))
a = a[0]
if end == 'EOF':
    b = len(lines)
else:
    bs = [i for i, l in enumerate(lines) if i > a and l.startswith(end)]
    if not bs:
        sys.exit('END not found: %r' % end)
    b = bs[0]
new = open(part, encoding='utf-8').read().rstrip('\n').split('\n')
out = lines[:a] + new + ([''] if end != 'EOF' else ['']) + lines[b:]
open(path, 'w', encoding='utf-8').write('\n'.join(out))
print('replaced lines %d..%d (%d lines) with %d lines' % (a + 1, b, b - a, len(new)))
