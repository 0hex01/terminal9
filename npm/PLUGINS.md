<img src="https://raw.githubusercontent.com/0hex01/terminal9/main/.github/redbar.svg" width="100%" height="8">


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

![cc ihetrsMaj oiT eoo mholrrepit p rls M auy gcsnl inCiyC0silh ch gutpMeanr a x oefrl0pl.ote1re a.obIethd tshcue Ueictf rMtia.e irle-oowlsitnysnn p e dboucseycniht dLoi0he udhtrTleei IdrxwtM c0 h b 1ee](https://img.shields.io/badge/-cc_ihetrsMaj_oiT_eoo_mholrrepit_p_rls_M_auy_gcsnl_inCiyC0silh_ch_gutpMeanr_a_x_oefrl0pl%2Eote1re_a%2EobIethd_tshcue_Ueictf_rMtia%2Ee_irle--oowlsitnysnn_p_e_dboucseycniht_dLoi0he_udhtrTleei_IdrxwtM_c0_h_b_1ee-red)

<img src="https://raw.githubusercontent.com/0hex01/terminal9/main/.github/redbar.svg" width="100%" height="8">
