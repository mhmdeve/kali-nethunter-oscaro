# M5.78 test

Fix: build failed at M5.73 assert — M5.77 short
oscaro-gui-log dropped the coredumpctl line.
Restored guarded (tail 5, silent if binary absent).
All setup asserts audited by simulation: only that
one was stale. Packaging README bumped to M5.78.

```bash
git pull
bash scripts/build-and-flash.sh
# phone: expect Phosh HOME directly
# phone root if not:
oscaro-gui-log
```
