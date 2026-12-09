# Test Integrity

- Never modify, weaken, skip, or delete an existing test assertion just to make a test suite pass.
- Treat every failing test as a potential production bug first; investigate and report the implementation root cause before touching any test file.
- Only modify a test if the requirement itself changed or was misunderstood, and explicitly explain why before editing.
