## Vim Leader Mappings

```
space -- reset default states (paste mode, search highlight, etc) and refresh terminal/tmux

a
b
  bb -- toggle bullet character between * and -
  bi -- indent and toggle bullet
  bI -- indent and toggle bullet, enter insert mode
  bo -- outdent and toggle bullet
  bO -- outdent and toggle bullet, enter insert mode
  b- -- change bullet character to -
  b* -- change bullet character to *
  b> -- change bullet character to >
  b+ -- change bullet character to +
  b. -- change bullet character to ..
c
  cc -- copy checklist to short file (Grocery.md -> GroceryShort.md)
  c> -- open short checklist in a vertical split
  co -- jump to next unchecked checkbox
  cO -- jump to previous unchecked checkbox
  cx -- jump to next checked checkbox
  cX -- jump to previous checked checkbox
  cu -- open code url window
d
  dn -- Date Normalize: change date under cursor to YYYY-MM-DD format
  dt -- Insert today's date in YYYY-MM-DD format, leave in insert mode
e
  eb -- error back (previous)
  ef -- error forward (next)
  el -- error list
f - autoFormat
  ff -- format (uses format external prog if available)
g - fuGitive
  gb -- git blame
  gc -- git commit
  gd -- git diff
  gp -- git grep
  gs -- git status
h
  hb -- gitgutter Hunk Back (previous)
  hf -- gitgutter Hunk Forward (next)
  hr -- gitgutter Hunk Revert
  hs -- gitgutter Hunk Stage
i
j
  ja -- Jump to Alternate File (test file/source file)
  jd -- LSP Jump to Definition
  ji -- LSP Jump to Implementation
  jr -- LSP Jump to References (find references)
  jt -- LSP Jump to Type Definition
k
l
  lf  -- LSP Format (range format when in visual mode)
  ll  -- LSP Hover
  lo  -- LSP Organize Imports
  lr  -- LSP Rename
  lsd -- LSP Symbols: Document
  lwd -- LSP Symbols: Workspace
  lx  -- LSP Fix
  l?  -- LSP Status
  l<space> -- LSP Code Action (Quick Fix)
m
n
o
p - Paste without clobbering system clipboard
q
r
s
  sp -- strip punctuation
  sq -- strip smart quotes
  ss -- strip all (trailing whitespace, smart quotes, punctuation)
  st -- strip trailing whitespace
t
  tt -- NERDTree toggle
u
  ura -- UML reverse arrow
  ure -- UML reverse entity
  urr -- UML reverse both entity + arrow
v
w
  w<leader>w -- open vimwiki diary today
  wi         -- open vimwiki diary index
  w<leader>i -- open vimwiki diary index generate links
  w<leader>p -- open vimwiki llm prompt diary today
  wc         -- open calendar (enter on date opens diary)
  wf         -- set filetype=vimwiki (vimwiki filetype sometimes changes to 'conf' when splitting window)
  wj         -- copy diary todo item to journal
  wm         -- append or update HH:MM timestamp to current line ('wiki Minute')
  wn         -- open vimwiki quickNote page
  w<leader>n -- write vimwiki quickNote page at current location
  wt         -- open vimwiki to-do page
  w<leader>t -- write vimwiki to-do page at current location
  wy         -- vimwiki diary yesterday
  wY         -- vimwiki diary tomorrow
  w-         -- toggle checkbox with dash instead of X (to mark as N/A)
  w<         -- open yesterday's wiki journal in new vsplit
  w>         -- open tomorrow's wiki journal in new vsplit
x
y
z
  zf -- toggle z/folding column visibility
  zz -- Zoom (ZoomWinTab)
/ - search (fzf + ripgrep) (same as <leader>[t )
  // -- search text (all files under vim pwd - on enter, uses loclist)
  /b -- search buffers
  /f -- search files
  /h -- search history
  /l -- search lines (current file)
  /t -- search text (all files under vim pwd - live fuzzy match)

-  -- open horizontal split (:split)
|  -- open vertical split (:vsplit)

. - open file explorer
  ..  -- open file explorer (:Explore)
  .-  -- open file explorer in horizontal split (:Sexplore)
  .|  -- open file explorer in vertical split (:Vexplore)
  .~  -- open file explorer in home directory
  .c  -- open file explorer in .config directory
  .d  -- open file explorer in documents directory
  .k  -- open file explorer in desktop directory
  .l  -- open file explorer in .config-local directory
  .p  -- open file explorer in projects directory
  .w  -- open file explorer in vimwiki directory

? - toggle list hidden characters
\ - toggle paste mode
` - insert markdown code block
  `<space> -- insert markdown code block, set into insert mode (normal or visual mode)
  `p -- insert current clipboard content inside markdown code block
; -- Startify

> - Align (Tabularize)
  >, -- align selected text using comma character
  >| -- align selected text using bar character

#
  ## -- set line numbers relative with current
  #a -- set line numbers absolute
  #x -- set line numbers hidden
= - evaluate math expression
  =a -- coc-Calc Append
  =r -- coc-Calc Replace
```

