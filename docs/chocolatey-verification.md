# Chocolatey verification for WhisperDesk

## Why v0.2.0 failed

The v0.2.0 log shows Chocolatey downloading the installer and verifying its SHA-256 successfully at `06:44:23.782` UTC. It starts Setup at `06:44:25.080` with `/VERYSILENT /SUPPRESSMSGBOXES /NORESTART`. Setup exits `1` at `06:44:26.157`. The verifier ran Windows Server 2019 build 17763. The shipped Inno Setup script sets `MinVersion=10.0.22000`, which rejects this build before the application or dependency provisioning starts. Inno documents exit `1` as an initialization failure. [Verifier log](https://gist.github.com/choco-bot/3843caaaf8c684d50e427ace2a41325b) · [Inno minimum version](https://jrsoftware.org/ishelp/topic_setup_minversion.htm) · [Inno exit codes](https://jrsoftware.org/ishelp/topic_setupexitcodes.htm)

## Compatibility decision

Windows 11 is the supported desktop release baseline. Python 3.12 supports older Windows versions, Qt 6.11 lists Windows 10 1809 or newer, and CTranslate2 publishes Windows x64 CPU wheels without a Windows 11 requirement in its installation docs. The app's AppUserModelID, WASAPI capture, and system animation preference code do not depend on Windows 11. The documented native dark-frame attribute starts at build 22000 and its failure is already handled as a cosmetic fallback. Those findings make Windows 10 a plausible candidate for separate qualification. They do not establish compatibility for the frozen app, loader, bundled native libraries, audio devices, and installer on that OS. [Python](https://docs.python.org/3.12/using/windows.html) · [Qt](https://doc.qt.io/qt-6.11/windows.html) · [CTranslate2](https://opennmt.net/CTranslate2/installation.html) · [Microsoft DWM attributes](https://learn.microsoft.com/en-us/windows/win32/api/dwmapi/ne-dwmapi-dwmwindowattribute)

The pinned CUDA 12.9.1 documentation lists Windows 10 22H2, Windows 11, and Server 2022/2025. The pinned cuDNN 9.10.2 matrix lists Windows 10, Windows 11, and Server 2022. Both omit Server 2019, and Qt's desktop platform table does not list Server 2019. CPU inference might run without GPU libraries, but supporting Server 2019 would require qualifying the whole CPU-only product and defining a separate support policy. Keep the existing OS floor and ask for an exemption. [CUDA 12.9.1 supported platforms](https://docs.nvidia.com/cuda/archive/12.9.1/cuda-installation-guide-microsoft-windows/index.html) · [cuDNN 9.10.2 support matrix](https://docs.nvidia.com/deeplearning/cudnn/backend/v9.10.2/reference/support-matrix.html)

## What the package checks

- Chocolatey checks the OS build and x64 architecture before downloading the installer. Standalone Inno Setup retains its independent OS check. Only successful installation returns an accepted exit code.
- The installer automatically selects CPU mode when its probe cannot open a CUDA device. The regular model download, SHA-256 checks, staging and inference check run in unattended installs. Logs record the phase that failed and paths to setup diagnostics.
- The package installs for the invoking named user. An elevated shell under the same username uses that account's HKCU, LocalAppData, Start menu and PATH. SYSTEM and the built-in service accounts are rejected. The package records its installing SID and uses the registered Inno uninstaller for that profile, including custom installation paths. Existing v0.2.0 users should start the upgrade under the original account so the new package can record the correct owner.
- The Windows CI job runs the exact generated `.nupkg` through Chocolatey before publication. It stages the copied installer in Chocolatey's regular download cache so the immutable public URL can stay in the package. Chocolatey's package checksum checks still run. The smoke test performs real CPU transcription and uninstall. A subsequent standalone setup asserts that the installed model is reused. The publication job also exercises the public download once the GitHub Release exists.

## Release and resubmission plan

1. Review and merge the focused packaging PR. Check the Windows build and smoke logs. Keep the v0.2.0 GitHub Release and its installer checksum intact.
2. Ask Chocolatey moderators through the package page for an exemption for the unsupported Server 2019 runner. Share the v0.2.0 failure log and supported-Windows installation and uninstall evidence.
3. After maintainer approval, create a new version tag, such as `v0.2.1`, from the merged commit. The tagged workflow will build, test and publish a fresh installer and submit the matching package. Confirm the package's official moderation status. [Chocolatey verifier exemption procedure](https://docs.chocolatey.org/en-us/community-repository/moderation/package-verifier/)

## Moderator request draft

> Please consider a package-verifier exemption for `whisperdesk`. WhisperDesk supports Windows 11 x64 starting at build 22000. The verifier ran Windows Server 2019 build 17763. For version 0.2.0 it downloaded the installer, verified its checksum, and received Inno Setup initialization exit code 1 roughly one second after starting the installer. The installer correctly rejects the unsupported OS before provisioning any files.
>
> The next submission will state the minimum platform explicitly and will reject unsupported systems with a clear error before download. The package remains silent on supported Windows and fails on errors. It performs real CPU inference during setup and validates the locked model download. Windows CI exercises the generated package, a real MP3 transcription, and silent uninstall before publication. We can share the build and test logs with the versioned submission. Can this package be exempted from the Server 2019 verifier, or reviewed using a Windows 11 verification environment?
>
> Verification result: https://gist.github.com/choco-bot/3843caaaf8c684d50e427ace2a41325b
