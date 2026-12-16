# feathers-ports

Modified builds of fourteen open-source CLAP effect plugins, made so that a host that offers the Feathers opt-in (level 1: parameter modulation display and assignment) can talk to their dials, knobs and sliders. **They are not the original authors' builds, are not affiliated with and not endorsed by the original authors**, who are credited below and in every download. In any other host they behave as the originals.

## The ports at a glance

Fifteen recipes under `ports/`: fourteen are published in the dated releases (thirteen GPL-3.0-or-later; Surge XT Effects **GPL-3.0-only**). Two are not: Crossover (name only, no editor) and Six Sines (built, **AGPL-3.0-or-later**, kept but not in this release: it is an *instrument*, and the Feathers release that goes with this one (0.4.0) hosts instruments only where notes reach them, in the Rack's chain; the port has not been auditioned inside Feathers yet). **The Linux x86-64 builds were built and run on one machine. The macOS (universal) and Windows x86-64 builds are built and load-checked on continuous-integration runners (`.github/workflows/ports-build.yml`) and have not been run in a DAW by us.**

- **What "-feathers" means:** the file and display name of the modified build (`HD26-feathers.clap`). The original plugin's CLAP id and every parameter id are kept, so patches, projects and automation made with the original load in it. **For the same reason a port and its original cannot be installed side by side in the same format** (a host sees one id twice): take one out. For Surge XT Effects that holds for its CLAP and for its VST3 alike. (The file name of Surge XT Effects has hyphens, `Surge-XT-Effects-feathers.clap`; hosts list it as "Surge XT Effects-feathers".)
- **Install:** one command (`curl -fsSL https://labs.owletrecords.com/ports/install.sh | bash` on macOS and Linux, `irm https://labs.owletrecords.com/ports/install.ps1 | iex` in PowerShell on Windows), or by hand: copy the `.clap` into your user CLAP folder (`~/.clap` on Linux, `~/Library/Audio/Plug-Ins/CLAP` on macOS, `%LOCALAPPDATA%\Programs\Common\CLAP` on Windows) and rescan. The macOS builds are signed ad hoc, not notarised; the Windows builds are not code-signed. **Do not keep the official build of the same plugin installed beside it: both have the same CLAP id.**
- **Needs, to be hosted in Feathers:** a Feathers build that has the entry-only export set and the scan and frame-teardown fixes, i.e. **not the released v0.3.0** (with v0.3.0 a plugin built against a shared libstdc++ can crash the scan). Other hosts: untested.

| port | upstream | licence of the build | level 1 on | status |
|---|---|---|---|---|
| Diopser, Spectral Compressor | nih-plug (Robbert van der Helm) | GPL-3.0-or-later (nih-plug ISC; vendored guest crate MIT) | `ParamSlider` (Diopser's Restricted slider too) | published |
| Gated, HD26, Lincoln, Nap, Satch, Six Pack, Tinylimit | tract-plugin-pack (Michael Dungan) | GPL-3.0-or-later | the rotary dials | published |
| Warp Zone, Wavetable Filter, Minitosis | tract-plugin-pack | GPL-3.0-or-later | their dials (Minitosis: effect dials and Mix) | published; end-to-end and soak runs recorded below |
| Surge XT Effects | Surge Synth Team (Surge XT 1.3.4) | **GPL-3.0-only** (JUCE and the VST3 SDK are taken under their GPL-3.0 option) | the rotary knobs; CLAP on Linux, macOS and Windows (the stable binding), plus a VST3 (draft binding) in the Linux, macOS and Windows folders, labelled | published (CLAP); the VST3 is a draft |
| Crossover | nih-plug | GPL-3.0-or-later | nothing: it has no editor (name and API patch only) | not published |
| Six Sines | baconpaul/six-sines | **AGPL-3.0-or-later** (upstream MIT sources, JUCE 8 under the AGPL) | knobs and sliders of the main panels, macros, DAHDSR sliders | built, kept, NOT in this release: an instrument; hosted by Feathers 0.4.0 in the Rack's chain, not yet auditioned there |

Not covered by any port: widgets that are not a plain dial or slider (XY pads, buttons, switches, choice controls, plots and waveforms, sequencer step sliders), and the pack's plugins without the shared dial path. Every build is a modified build, not the author's and not endorsed by them.
Spectral Compressor's editor photographs are black in the Linux test venue (software rasterisation): for it only the pick, the drag and the host's record are verified, not the look of the overlay.

# nih-plug ports

Builds of three GPL nih-plug plugins (Diopser, Spectral Compressor, Crossover) with a small patch series, so that a host which offers the Feathers opt-in
(level 1, parameter modulation display) is talked to by their sliders. **Modified builds, not the authors' and not endorsed by them.** They carry the name
"<Name>-feathers" and keep the original CLAP id and every parameter id.

GPL-3.0-or-later, no warranty (the patches are under the licence of the file they change: nih-plug ISC, the plugins GPL-3.0-or-later; `nih_plug_vizia/optin_guest` is MIT, copied from the Feathers device SDK).

    scripts/build-port.sh diopser [--baseline]     # also: spectral-compressor, crossover

- `ports/nih-plug/SOURCE`: the pinned upstream archive (commit, sha256). The script refuses a download that differs.
- `ports/nih-plug/series/`: 0001 `GuiContext::host_extension()` / `param_host_id()` (65 lines of code; applies at the pinned commit with offsets only);
  0002 level 1 in `nih_plug_vizia`: the host's table is looked up once per editor (`ParamModel`), `ParamWidgetBase::host_assign_click()`, called by `ParamSlider`
  and Diopser's `RestrictedParamSlider` (each: 2 lines), plus the vendored MIT crate and the Cargo.lock entry it needs for `--locked`.
- `ports/<plugin>/patches/`: the name (one line); `ports/<plugin>/recipe`: package, names, CLAP id, library file.
- Build: `env -i`, scratch HOME and CARGO_HOME under `work/`, `cargo build --release --locked`, nightly toolchain (nih-plug needs `#![feature]`; stable fails with E0554),
  `gcc-14` as compiler and linker (this machine has no `cc`; set FEATHERS_PORTS_CC). Output in `dist/<port>/` with a MODIFIED-NOTICE.txt beside the .clap.
- The tree is initialised as its own git repository before patching: `git apply` inside another repository silently SKIPS paths it thinks are outside the current
  directory (found the hard way: the first build was unpatched). The script now fails if the patches changed nothing.

On the value road (a host that modulates a parameter through its value, the plugin offering no `param_mod`) the record carries base and live offset: the slider's fill and
label then show the BASE, the band starts at it and the mark sits at base + offset (`shown_base`, `base_norm`); seen drawn with a test-only Diopser whose parameters are
automatable and not modulatable (not part of the series), and the 245 pixels that differ without the mark are all inside the slider.

Level 1 as built: the reach as a band along the foot of the slider, the live-value mark (only when a host publishes a live offset; Feathers' host does not, so that
branch has not been seen drawn), the assign glow, the press as the pick and the drag for the amount (rise over 600 logical pixels), `draws_from_base`; all in
`nih_plug_vizia/src/widgets/host_marks.rs` and `ParamWidgetBase`, used by the stock `ParamSlider` and by Diopser's `RestrictedParamSlider` (+21 lines there).
Alt is the host's own: it drops the flags, so the slider sees a plain press.
Verified in Feathers' host with its end-to-end editor case (patched vs baseline, extension on and off, photographs and rendered audio); `captures/diopser-assign-route-340.png` is a capture of Diopser's editor in the test host (340 px wide).
Not covered: Diopser's XY pad and buttons, Spectral Compressor's mode button, any widget that is not a `ParamSlider`; the Restricted slider's band is clamped to its
safe-mode range.
Not endorsed by, or affiliated with, the original authors.


## The tract-pack series (eleven plugins)

Gated, HD26, Lincoln, Nap, Satch, Six Pack and Tinylimit (the first seven; see below for the other four) of the tract-plugin-pack project (GPL-3.0-or-later, by Michael Dungan), built from its master of 2026-11-28 (`fa2f090`) with level 1 on their dials.
Same rules as above: "<Name>-feathers", the CLAP id (`com.mpd.<name>`) and every parameter id kept, a MODIFIED-NOTICE.txt beside the .clap. Warp Zone, Wavetable Filter, Minitosis and Miff were added afterwards, each with its own 0002 (level 1 on its dials; on Miff the Mix and Gain dials only, because its Length is not automatable in the original), eleven of the pack in all. The five without the shared dial path
(Gain Brain, GS Meter, Imagine, Multosis, Pope Scope) are not ported: built unpatched they would only repeat the author's own builds.

    scripts/build-port.sh hd26 [--baseline]     # also: gated, lincoln, nap, satch, six-pack, tinylimit   (stable toolchain, --locked, one shared target dir)

- `ports/tract-pack/SOURCE`: two pinned archives, the pack at `fa2f090` and the author's nih-plug fork at `6d31da0` (the revision the pack's Cargo.lock pins), unpacked at `nih-plug/`.
- `ports/tract-pack/series/`: 0001 the fork's `GuiContext::host_extension()` / `param_host_id()` (65 lines of code); 0002 the wiring: `[patch]` of the fork to the unpacked copy, the vendored MIT crate `optin-guest`
  (the Feathers device SDK's, v1 frozen id, version 0.1.0), the Cargo.lock lines `--locked` needs; 0003 `tiny-skia-widgets/src/host_modulation.rs` (the editor's side: finding the table, the pick and drag, the fill's base)
  and the host overlay in `param_dial.rs` (the reach ring and the assign glow).
- `ports/<plugin>/patches/`: 0001 the name; 0002 the plugin's editor (the overlay on each dial, the press and the drag handed to the host, the fill from the record's base).
- What the series learned from the Diopser port: the frozen v1 id through the crate at its current version; on the value road (a host that modulates through the value and publishes the user's base) the dial's fill stands at
  the base, not at the host-moved value (`HostModulation::base`, with a unit test and a known-bad); the end of a drag reports its travel; the drag's travel is the dial's own (rise over the dial's drag distance; Lincoln's is 210 px times its window scale, found by running it).
  Not applicable here: a drag along a horizontal control and a travel scaled to a restricted range (these seven draw only rotary dials, every one over its whole range).
- Verified in Feathers' host with its end-to-end editor case (patched vs baseline, extension on and off, photographs, rendered audio) for HD26, Satch, Tinylimit (both display scales) and Nap (1x; at 1.75x its window is taller than the test display, so
  the glow photograph cannot differ there); HD26 also on the value road with a test-only build whose parameters are not modulatable (not part of the series). Gated and Six Pack: run in the case at 1x for the pick, the drag and the glow (Gated's window is taller than the test display at 1.75x, so that photograph cannot differ; Six Pack's live spectrum bars move between photographs, so its final plain-vs-base photograph comparison is blind); Lincoln: full case green with its own drag distance (210 px times its window scale), which the case now takes as `_PIXELS`.
- Soak (handler build), patched and baseline, 5 runs each for all seven: identical verdicts, no crash.
- Warp Zone, Wavetable Filter and Minitosis (run 2026-12-10, Linux, scratch HOME, the built `.clap` files of the release): the editor case (patched vs baseline, extension on and off, photographs under reduced motion, the pick, the reach, the drag and its travel, the plain hand without an assign) and the routed-dial case, both green, on Warp Zone's Shift dial (124,37 in its 600x400 window), Wavetable Filter's Freq dial (516,590 in 900x640) and Minitosis's Mix dial (808,155 in 1140x704). Minitosis opens on the effect "None", where Mix is the only dial the port covers, and Mix rests at its maximum, where the plain-hand check cannot move it: that run starts from a hand-made state with Mix at 0.5 (the CLAP state is a u64 length and the JSON). Minitosis's effect dials are recorded in the note below (2026-12-10, later). Soak (3 runs each, patched and baseline, handler build): Warp Zone and Wavetable Filter PASS 21 / SKIP 1, Minitosis PASS 20 / SKIP 2, no fail, crash or hang, identical for both builds.
Not endorsed by, or affiliated with, the original authors.

## The Six Sines port (one plugin; CMake; AGPL-3.0-or-later; built but NOT published)

Six Sines is an instrument. The hostability check below (`scripts/check-hostable.py`) is the audio-effect rule of Feathers before 0.4.0, and Six Sines declares `instrument`; the Plugin device of Feathers 0.4.0 hosts instruments where notes reach them (the Rack's chain), but the port has not been auditioned there, so it is not part of any release. The recipe is `published=no`; everything below is the finished work, kept.

**Licence of this one, which differs from the GPL-3.0-or-later ports above: AGPL-3.0-or-later for the combined binary.** The upstream sources say "This source repo is released under the MIT license,
but has GPL3 dependencies, as such the combined work will be released under GPL3"; this build links JUCE 8, which is offered under the AGPL-3.0, so the binary would be distributed under the AGPL-3.0-or-later
(the GPL-3 text ships beside it too, with the licences of the bundled zlib, libpng and libjpeg and of the two OFL fonts, Manrope and Anonymous Pro). The patches are under the licence of the file they change
(MIT). The upstream factory patches are embedded in the plugin by cmrc and are covered by the upstream source's MIT licence. Credits as in the project's own doc/ack.md, shipped as licenses/six-sines-ack.md.

    scripts/build-port-cmake.sh six-sines [--baseline]     # --baseline: only the CLAP-only/name patch; FEATHERS_PORTS_PREPARE_ONLY=1 stops after the patches

- Name "Six-Sines-feathers"; both CLAP ids (`org.baconpaul.six-sines`, `org.baconpaul.six-sines.seven-outs`) and every parameter id kept. Modified build, not the author's, not endorsed by them.
- `ports/six-sines/SOURCE`: the repository at v1.2.1 (`18ecb36`) and its 17 submodules at the commits it pins, each a sha256-pinned archive unpacked at its path. The build uses no git and no network.
- `ports/six-sines/patches/`: 0001 CLAP only (no standalone, VST3 or installer) and the name; 0002 the vendored MIT guest headers; 0003 host modulation in sst-jucegui (the pick, the assign drag, the reach ring and the glow on knobs
  and sliders); 0004 the editor's install of it, with a poll of the host's change counter so the editor repaints when a route changes.
- Built with /usr/bin/cmake (4.4.5), ninja and g++-14, `-DCOPY_AFTER_BUILD=OFF` (the project's default copies every build into `~/.clap`). The tools actually used are written to BUILD-RECIPE.txt beside the result.
- Verified in Feathers' host (Linux, scratch HOME): the end-to-end editor case on the Main Pan knob, the Macro 1 Level knob and the Main Env Attack slider (patched build 59/59 and 449 to 451 checks, the unpatched build as the guest red at the first check, extension-off photographs equal the baseline's); the build was redone from the pinned archives by scripts/build-port-cmake.sh (same size, different bytes: the path prefix map and the BUILD_VERSION the script writes); with the installed Feathers plugin the scan of the port and of the unpatched build 10 of 10 clean; soak 5 of 5 each, 39 pass, 0 fail, 0 crash, 0 hang. Audio identity was not measured: the diff touches no DSP file.
- NOT covered: switches, discrete (choice) controls, the custom plots and waveforms, the sequencer's step sliders. The knobs and sliders of the main panels, the macros and the DAHDSR sliders are.

## Compatibility notes

- Spectral Compressor's editor photographs are black in the Linux test venue (software rasterisation), so for it only the pick, the drag and the host's record are verified there, not the look of the overlay.


### Minitosis effect dials (note of 2026-12-10, Linux, scratch HOME, the built `.clap` of the release)

The effect dials are drawn over by the same code as Mix (`host_dials` in the patch: the continuous dials of the effect on show, then Mix), so they were exercised with an effect chosen in a hand-made state (`effect` and `mix` set; the plugin's state is a u64 length and the JSON). Editor case (patched vs baseline, extension on and off, photographs under reduced motion, pick, reach, drag and its travel, the plain hand) and, for one dial, the routed-dial case, all green:
- SVF: Cutoff and Resonance.
- Reverb: Decay, Damping, Mod, Pre-delay and Width. Width rests at its maximum, where the plain hand cannot move it, so that run starts from Width at 0.5 (as for Mix).
- Phaser: Center, Feedback and Stereo.
- Routed dial: Reverb Decay.

**Not covered by level 1, by design:** a parameter shown as a dropdown instead of a dial (for example SVF's Type and Poles) and the effect chooser itself. The effect chooser is not automatable. **Not exercised:** the other forty-odd effects, which take the same code path with their own dial positions; only the three above were driven.
