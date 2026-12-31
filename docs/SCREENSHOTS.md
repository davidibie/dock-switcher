# Native screenshots

Capture the real app, using sample profiles and no private information. Save menu bar and profile editor captures at `docs/menu-bar.png` and `docs/profile-editor.png`, respectively. Crop to a comparable aspect ratio; avoid modifying UI labels or implying unsupported functionality.

After both files exist and have been reviewed, paste the following directly into the root README under **Demo**:

```html
<table>
  <tr>
    <td width="50%"><img src="docs/menu-bar.png" alt="Dock Switcher menu with Work, School and Personal profiles" width="100%"><br><strong>Menu-bar picker</strong><br>Choose a profile or enable automatic switching.</td>
    <td width="50%"><img src="docs/profile-editor.png" alt="Manage profiles editor with pinned apps and desktop assignments" width="100%"><br><strong>Profile editor</strong><br>Edit app order, spacers and desktop bindings.</td>
  </tr>
</table>
```

These are planned captures, not screenshots already available. Do not add broken links to the main README or use the old Lua UI as a substitute.
