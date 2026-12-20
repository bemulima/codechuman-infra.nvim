" A local drawer section. Never register a database URL, query helper or password.
function! s:draw(nodes, level) dict abort
  for node in a:nodes
    if has_key(node, 'children')
      call self.add(node.label, 'call_method', 'dit_toggle', node.expanded ? '▾' : '▸',
            \ '', a:level, {'dit_node': node})
      if node.expanded
        call self.dit_draw(node.children, a:level + 1)
      endif
    else
      call self.add(node.label, 'noaction', 'help', '·', '', a:level)
    endif
  endfor
endfunction

function! s:toggle() dict abort
  let node = self.get_current_item().dit_node
  let node.expanded = !node.expanded
  call self.render()
endfunction

function! s:header() dict abort
  call self.dit_draw(self.dit_nodes, 0)
  call self.add('f find table · Enter toggle · q close', 'noaction', 'help', '', '', 0)
  call self.add('Dadbod connections', 'noaction', 'help', '', '', 0)
  call self.dit_header()
endfunction

function! s:clear() abort
  let drawer = db_ui#drawer#get()
  if has_key(drawer, 'dit_header')
    let drawer.render_help = remove(drawer, 'dit_header')
    unlet drawer.dit_nodes drawer.dit_draw drawer.dit_toggle
    let drawer.content = []
  endif
endfunction

function! dit_tree#show(nodes) abort
  call db_ui#open('')
  let drawer = db_ui#drawer#get()
  if &filetype !=# 'dbui' || !has_key(drawer, 'render_help') || !has_key(drawer, 'add')
    throw 'DBUI_VERSION_UNSUPPORTED'
  endif
  setlocal noswapfile nomodeline noundofile
  let b:dit_local_only = 1
  if !has_key(drawer, 'dit_header')
    let drawer.dit_header = drawer.render_help
    let drawer.render_help = function('s:header')
    let drawer.dit_draw = function('s:draw')
    let drawer.dit_toggle = function('s:toggle')
    autocmd BufWipeout <buffer> ++once call s:clear()
  endif
  let drawer.dit_nodes = a:nodes
  call drawer.render()
  call cursor(1, 1)
  return bufnr()
endfunction

" Select by identity so duplicate names in different schemas stay distinct.
function! dit_tree#reveal(schema, relation) abort
  let drawer = db_ui#drawer#get()
  let root = drawer.dit_nodes[0]
  let schema = root.children[a:schema - 1]
  let relation = schema.children[a:relation - 1]
  let root.expanded = 1
  let schema.expanded = 1
  let relation.expanded = 1
  call drawer.render()
  let row = 1
  for item in drawer.content
    if get(item, 'dit_node', {}) is relation
      call cursor(row, 1)
      normal! zt
      return
    endif
    let row += 1
  endfor
endfunction
