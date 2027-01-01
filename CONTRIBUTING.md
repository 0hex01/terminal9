<img src="https://raw.githubusercontent.com/0hex01/terminal9/main/.github/redbar.svg" width="100%" height="8">

# Contributing to Terminal9

## Building from source

```sh
sudo apt install build-essential pkgconf libgtk-3-dev libvte-2.91-dev \
    libgnutls28-dev
make            # builds ./terminal9 and network/enter
```

See BUILD.md for packaging (`make package`) and install (`make install`)
targets.

## Running the tests

```sh
make tests/selection tests/native-plugin-abi   # build test binaries
```

Interactive test groups live under `tests/`; see tests/README or the
`--help` of each test for usage. GUI and broker tests need a live desktop
session and the terminal9-network broker installed.

## Submitting changes

- Fork, branch, open a pull request against `main`.
- Keep changes focused; one topic per PR.
- Follow the existing code style (no new dependencies without discussion;
  Kodachi compatibility means probing for tools and degrading gracefully).
- Include a CHANGELOG.md entry for user-visible changes.

## Reporting issues

Bugs and feature requests: GitHub Issues on this repository. Security
problems: see SECURITY.md — do not file public issues for undisclosed
vulnerabilities.

<div align="center">
<pre>
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
© |M|I|C|H|A|E|L| |M|c|C|L|U|R|E|
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
</pre>
</div>

![cc ihetrsMaj oiT eoo mholrrepit p rls M auy gcsnl inCiyC0silh ch gutpMeanr a x oefrl0pl.ote1re a.obIethd tshcue Ueictf rMtia.e irle-oowlsitnysnn p e dboucseycniht dLoi0he udhtrTleei IdrxwtM c0 h b 1ee](https://img.shields.io/badge/-cc_ihetrsMaj_oiT_eoo_mholrrepit_p_rls_M_auy_gcsnl_inCiyC0silh_ch_gutpMeanr_a_x_oefrl0pl%2Eote1re_a%2EobIethd_tshcue_Ueictf_rMtia%2Ee_irle--oowlsitnysnn_p_e_dboucseycniht_dLoi0he_udhtrTleei_IdrxwtM_c0_h_b_1ee-red)

<img src="https://raw.githubusercontent.com/0hex01/terminal9/main/.github/redbar.svg" width="100%" height="8">
