![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)

# Terminal9 Bash Plugins

Interactive Bash panes load `*.bash` plugins in this order:

1. Installed plugins under `/usr/share/terminal9/plugins`
2. Build-tree plugins under `plugins/`
3. The optional directory in `TERMINAL9_PLUGIN_DIR`
4. User plugins under `${XDG_CONFIG_HOME:-$HOME/.config}/terminal9/plugins`

Files load alphabetically within each directory. A same-named file in a later
directory replaces the earlier copy, and user plugins load last. A plugin is
a Bash script; define a function and open a new pane to use it. From Terminal9,
run
`plugin /path/to/my-plugin.bash` to install a copy persistently and load it in
the current pane. Use `list plugins` to inspect plugins loaded in the current
pane, `adopt plugins` to make file-installed plugins apt-managed,
and `delete plugins` to select and remove a persistent user plugin.
Deletion removes the user launcher and files/data registered in its cleanup
manifest; a same-named project/system plugin may still load.
Definitions already loaded remain active until the current pane
closes. The Debian package includes `terminal9_hello` as an example.

Plugins are trusted shell code and run with the same permissions and isolation
as their pane. Do not install plugins from untrusted sources. The separate
`9vm` guest does not load host Terminal9 plugins.

<div align="center">
<pre>
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
© |M|I|C|H|A|E|L| |M|c|C|L|U|R|E|
  +-+-+-+-+-+-+-+-+ +-+-+-+-+-+-+
</pre>
</div>

![Guvf vf n cebqhpgvba ol 5urk56 jvgu pbcljevgr orybatvat gb Zvpunry ZpPyher. Vg snyyf haqre gur ZVG Yvprafr. Hfr bs guvf cebwrpg be nal cneg gurer-va fubhyq or perqvgrq gb Zvpunry ZpPyher be fvzcyl 5urk56.](https://img.shields.io/badge/-Guvf_vf_n_cebqhpgvba_ol_5urk56_jvgu_pbcljevgr_orybatvat_gb_Zvpunry_ZpPyher%2E_Vg_snyyf_haqre_gur_ZVG_Yvprafr%2E_Hfr_bs_guvf_cebwrpg_be_nal_cneg_gurer--va_fubhyq_or_perqvgrq_gb_Zvpunry_ZpPyher_be_fvzcyl_5urk56%2E-red?style=for-the-badge)
