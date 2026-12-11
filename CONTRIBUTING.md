# Contributing to Duetoo

Thank you for your interest in contributing! This is an MVP project with plenty of room for improvement.

## Priority Areas

1. **Hardware Testing** - The #1 priority is testing on real hardware
   - Test on actual Huawei MatePad 11
   - Test on other Android tablets
   - Report what works and what doesn't

2. **Performance Optimization**
   - Reduce video latency
   - Optimize encoding/decoding parameters
   - Improve touch responsiveness

3. **Feature Additions**
   - Clipboard sharing
   - File drag-and-drop
   - Audio streaming
   - Better UI/UX

4. **Platform Support**
   - Test on Intel Macs
   - Test on different macOS versions
   - Support older Android versions

5. **Code Quality**
   - Better error handling
   - Add unit tests
   - Improve documentation

## How to Contribute

### Reporting Issues

Please include:
- Your macOS version
- Your tablet model and Android/HarmonyOS version
- Steps to reproduce
- Expected vs actual behavior
- Screenshots or videos if possible

### Pull Requests

1. Fork the repository
2. Create a feature branch: `git checkout -b feature/my-feature`
3. Make your changes
4. Test on real hardware if possible
5. Commit with clear messages
6. Push and create a PR

### Code Style

**Swift:**
- Use Swift conventions
- 4 spaces for indentation
- Clear, descriptive names
- Add comments for complex logic

**Kotlin:**
- Follow Kotlin conventions
- 4 spaces for indentation
- Use data classes where appropriate
- Leverage coroutines for async work

### Testing

- Test on real hardware before submitting
- Document what was tested in PR description
- Add any new setup steps to README
- Run the local CI one-liners in `BUILD.md` before opening a PR (`feature/*` → `dev`)
- PRs to `dev`/`main` must keep gated coverage at or above `ci/coverage-baseline.json` and cover ≥ 90% of new/changed gated lines

## Areas Needing Help

### Immediate
- [ ] Test virtual display creation on real Mac
- [ ] Test video streaming end-to-end
- [ ] Test touch input accuracy
- [ ] Measure actual latency

### Short-term
- [ ] Add clipboard sharing
- [ ] Implement QR code scanner
- [ ] Add settings UI
- [ ] Improve error messages
- [ ] Add proper app icons

### Long-term
- [ ] File transfer support
- [ ] Audio streaming
- [ ] Multi-tablet support
- [ ] Stylus pressure sensitivity
- [ ] Fallback to screen mirroring if virtual display fails

## Questions?

Open an issue for discussion!

## License

By contributing, you agree that your contributions will be licensed under the MIT License.
