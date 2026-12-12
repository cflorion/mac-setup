import type { Register, ThemeSetArgs } from 'claude-code'

import { makeColors } from './make-colors.js'

// Two looks in one theme; the app keeps following the system's light/dark mode.
//
// Dark: pure black (#000000) behind every text. The page, cards, panels and
// menus all share it, so only the borders separate them. Text is white, then
// two greys that stay above 10:1 on black.
//
// Light: made for a color e-ink screen (Kaleido: a black-and-white panel under
// a color filter, 16 grey levels, washed-out colors, half the resolution in
// color). So: pure white everywhere, pure black text, no tints. Every grey is
// one of the panel's 16 native levels (#000000, #111111 ... #ffffff), which it
// shows flat instead of dithering, and the faintest ones are white. Colors are
// few, dark and saturated so they survive the filter, and they only back up a
// meaning that the words already carry.
const BLACK = '#000000'
const WHITE = '#ffffff'

const { theme, problems } = makeColors({
  label: 'Noir pur',
  // Stronger borders and focus rings, in both modes.
  contrast: 'more',
  light: {
    roles: { accent: { seed: '#0044dd', fillShade: 600 }, danger: '#cc0000', success: '#007700', warning: '#aa5500', pro: '#7700bb' },
    git: {
      added: '#007700',
      removed: '#cc0000',
      modified: '#885500',
      merged: '#6600bb',
      closed: '#cc0000',
      conflicting: '#aa4400',
      draft: '#555555',
    },
    gray: {
      anchors: {
        'surface-0': WHITE,
        'surface-1': WHITE,
        'surface-2': WHITE,
        'surface-3': WHITE,
        'text-primary': BLACK,
        'text-secondary': BLACK,
        'text-muted': '#333333',
      },
      stops: {
        30: WHITE,
        40: WHITE,
        50: '#eeeeee',
        60: '#eeeeee',
        70: '#dddddd',
        80: '#dddddd',
        90: '#cccccc',
        100: '#cccccc',
        150: '#bbbbbb',
        200: '#999999',
        250: '#777777',
        300: '#555555',
        350: '#444444',
        400: '#333333',
        450: '#111111',
        500: BLACK,
        550: BLACK,
      },
    },
  },
  dark: {
    roles: { accent: '#6cb6ff', danger: '#ff6b6b', success: '#5fd38d', warning: '#f0b429', pro: '#c49bff' },
    gray: {
      anchors: {
        'surface-0': BLACK,
        'surface-1': BLACK,
        'surface-2': BLACK,
        'surface-3': BLACK,
        'text-primary': WHITE,
        'text-secondary': '#e0e0e0',
        'text-muted': '#b8b8b8',
      },
    },
  },
})

// The ground under the whole window is the page color of the mode showing, so
// the translucent sidebar sits on pure black in dark mode instead of a grey.
const COLORS: ThemeSetArgs = { colors: theme, backdrop: { color: 'surface-0' } }

// The person's bubble has the page's color, so a thin outline marks it: near
// black on white, light grey on black.
const LOOK: ThemeSetArgs = {
  ...COLORS,
  style: {
    UserMessage: { backgroundColor: 'surface-0', color: 'text-primary', borderColor: 'text-muted', borderWidth: 1 },
  },
}

export const register: Register = on => {
  on('session.start', async ($, e, next) => {
    const unpainted = problems.find(line => line.startsWith("Desktop won't paint"))

    if (unpainted !== undefined) {
      $.ui.toast(unpainted)
    }

    try {
      await $.theme.set(LOOK)
    } catch (error) {
      // A build that takes no `style`: keep the colors.
      $.ui.log(String(error))
      await $.theme.set(COLORS)
    }

    return next(e)
  })
}
