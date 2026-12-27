# Community Yocto Test Builds

Kas configuration for building upstream Yocto (OpenEmbedded-Core, meta-openembedded, meta-poky and community BSP layers) at a given release, plus the `meta-dmoseley-local-config` layer and its `dmoseley-distro`, to check that the result builds and boots.

## Language

**Release**:
A named Yocto release, e.g. wrynose. Each release has its own kas file.
_Avoid_: Version, branch

**Target**:
A MACHINE name built and tested for a release. The unit that gets built.
_Avoid_: Build, config, job, board

**Kas file**:
One kas YAML configuration describing the layers and settings for a release.
_Avoid_: Manifest, recipe

**Base config**:
The kas file holding settings shared by every release's kas file, which they include.
_Avoid_: Common file, template

**Overlay**:
A kas file that adds the vendor layers for one family of targets, such as meta-ti or meta-raspberrypi. The driver includes it only when building a target in that family.
_Avoid_: BSP file, machine file
