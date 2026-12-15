/**
 * Strata Syntax Maps — the scope map.
 *
 * One rule per semantic role, keyed by TextMate scope path. Shiki resolves a
 * token by matching the deepest scope name against the deepest selector path it
 * can reach, so selector dot-depth decides the winner between `variable.other`
 * and `variable.other.constant`; declaration order only breaks exact ties. The
 * map deliberately goes far past Shiki's flat CSS-variables buckets: types,
 * variables, decorators, tags, attributes, numbers, escapes, regexes, property
 * keys, headings, quotes, list markers, diff states and errors are each their
 * own role instead of collapsing into "keyword"/"function"/foreground.
 *
 * Every path here is reachable in at least one grammar the Strata client can
 * load — verify.js checks that against Shiki's 235 grammars. Paths that no
 * grammar can ever emit were dropped rather than kept as decoration.
 *
 * `style` carries the font-style bits vscode-textmate resolves independently of
 * color (the same way the upstream theme's emphasis/strong rules work).
 */

export const MAP = [
  // --- Exceptions Shiki keeps for hierarchy (preserved from upstream) ---
  { scope: ['keyword.operator.accessor', 'meta.template.expression', 'markup.fenced_code meta.embedded.block'], role: 'foreground' },

  // --- Font style (resolved independently of color, as in vscode-textmate) ---
  { scope: ['emphasis'], style: 'italic' },
  { scope: ['strong', 'markup.bold.markdown'], style: 'bold' },
  { scope: ['markup.italic.markdown'], style: 'italic' },
  { scope: ['meta.link.inline.markdown'], style: 'underline', role: 'token-link' },

  // --- Comment ---
  { scope: ['comment', 'comment.block.documentation'], role: 'token-comment', style: 'italic' },
  { scope: ['string.quoted.docstring.multi'], role: 'token-comment' },

  // --- Keyword, storage, operator ---
  { scope: ['keyword', 'constant.keyword.clojure'], role: 'token-keyword' },
  { scope: ['keyword.control', 'keyword.control.flow', 'keyword.control.import'], role: 'token-keyword' },
  { scope: ['storage.modifier', 'storage.type', 'storage.type.function', 'storage.type.primitive'], role: 'token-storage' },
  { scope: ['keyword.operator', 'punctuation.definition.variable'], role: 'token-operator' },

  // --- Types and classes ---
  { scope: ['entity.name.type', 'entity.other.inherited-class'], role: 'token-type' },
  { scope: ['entity.name.type.class', 'entity.name.type.struct', 'entity.name.type.interface'], role: 'token-type' },
  { scope: ['support.type', 'support.class'], role: 'token-type' },

  // --- Functions ---
  { scope: ['entity.name.function', 'entity.name.function.macro'], role: 'token-function' },
  { scope: ['support.function'], role: 'token-function' },
  { scope: ['meta.function-call'], role: 'token-function' },

  // --- Variables ---
  { scope: ['variable.other', 'variable.other.readwrite', 'variable.other.object'], role: 'token-variable' },
  { scope: ['variable.other.constant', 'variable.other.enummember'], role: 'token-constant' },
  { scope: ['variable.language', 'variable.language.special.self'], role: 'token-self' },
  { scope: ['variable.parameter', 'variable.parameter.function'], role: 'token-parameter' },

  // --- Literals ---
  { scope: ['constant.numeric', 'constant.numeric.integer', 'constant.numeric.float'], role: 'token-number' },
  { scope: ['constant.language', 'constant.other.placeholder', 'constant.character.format.placeholder'], role: 'token-constant' },
  { scope: ['constant.other.symbol', 'constant.language.symbol'], role: 'token-symbol' },
  { scope: ['constant.character.escape'], role: 'token-escape' },

  // --- Strings, interpolation, regex ---
  { scope: ['string', 'string.quoted'], role: 'token-string' },
  { scope: ['string.interpolated', 'string.template', 'string.unquoted.plain.out.yaml'], role: 'token-string-expression' },
  { scope: ['punctuation.definition.template-expression'], role: 'token-string-expression' },
  { scope: ['string.regexp', 'constant.character.escape.regexp'], role: 'token-regexp' },

  // --- Keys, tags, attributes, decorators ---
  { scope: ['meta.property-name', 'meta.property-value', 'support.type.property-name.json'], role: 'token-property' },
  { scope: ['entity.name.tag.yaml', 'meta.mapping.key'], role: 'token-property' },
  { scope: ['entity.name.tag'], role: 'token-tag' },
  { scope: ['entity.other.attribute-name'], role: 'token-attribute' },
  { scope: ['meta.decorator', 'meta.annotation', 'punctuation.definition.annotation'], role: 'token-decorator', style: 'italic' },

  // --- Punctuation ---
  { scope: ['punctuation', 'punctuation.definition', 'punctuation.separator', 'punctuation.separator.key-value', 'punctuation.definition.arguments', 'punctuation.definition.dict', 'punctuation.definition.block', 'meta.brace'], role: 'token-punctuation' },

  // --- Markup (non-code content, formatted like the browser renders .md) ---
  { scope: ['markup.heading', 'entity.name.section'], role: 'token-heading', style: 'bold' },
  { scope: ['markup.quote'], role: 'token-quote', style: 'italic' },
  { scope: ['punctuation.definition.list.begin.markdown', 'markup.list.numbered.markdown', 'markup.list.unnumbered.markdown'], role: 'token-list-marker' },
  { scope: ['markup.bold.markdown', 'markup.italic.markdown'], role: 'token-emphasis' },
  { scope: ['markup.inline.raw.string', 'markup.raw.inline'], role: 'token-inline-code' },
  { scope: ['markup.fenced_code'], role: 'token-string' },
  { scope: ['markup.underline.link', 'punctuation.definition.metadata.markdown', 'string.other.link.title.markdown', 'string.other.link.description.markdown'], role: 'token-link', style: 'underline' },

  // --- Diff states (referenced by Shiki's theme but never defined in the sheet) ---
  { scope: ['markup.inserted', 'meta.diff.header.to-file', 'punctuation.definition.inserted'], role: 'token-inserted' },
  { scope: ['markup.deleted', 'meta.diff.header.from-file', 'punctuation.definition.deleted'], role: 'token-deleted' },
  { scope: ['markup.changed', 'punctuation.definition.changed'], role: 'token-changed' },

  // --- Errors ---
  { scope: ['invalid', 'invalid.illegal', 'invalid.deprecated'], role: 'token-error' },
];

/** Terminals resolve through the theme `colors` block, not tokenColors. */
export const ANSI = [
  'ansi-black', 'ansi-red', 'ansi-green', 'ansi-yellow', 'ansi-blue',
  'ansi-magenta', 'ansi-cyan', 'ansi-white',
  'ansi-bright-black', 'ansi-bright-red', 'ansi-bright-green', 'ansi-bright-yellow',
  'ansi-bright-blue', 'ansi-bright-magenta', 'ansi-bright-cyan', 'ansi-bright-white',
];
