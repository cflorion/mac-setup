import type { Register, ThemeSetArgs } from 'claude-code'

import { makeColors } from './make-colors.js'

// Two looks in one theme; the app keeps following the system's light/dark mode.
//
// Dark: made for an OLED screen and tired eyes, so as few lit pixels as
// possible. Pure black (#000000) behind every text: the page, cards, panels
// and menus all share it. Text is a soft white (#d9d9d9, 85 %): pure white on
// black glares and halos, below ~80 % it gets harder to read. Then two greys,
// #bdbdbd and #8f8f8f (still 6:1). Borders and separators are drawn from the
// lightest grey (gray-0) at low opacity, so pinning gray-0 to the text color
// keeps them faint, and `contrast: 'more'` stays off (it drew the separators
// #8c8c8c; it covers both modes, so light mode lost it too, and reading the
// system mode from this hook through child_process made the app drop the
// theme). make-colors warns that borders are under the design system's
// contrast, which is the point. Accents are softer than stock.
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
const SOFT_WHITE = '#d9d9d9'

const { theme, problems } = makeColors({
  label: 'Noir pur',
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
    roles: {
      // fillShade 400: a lighter fill, so the black text on buttons stays above 4.5:1.
      accent: { seed: '#6aa6d6', fillShade: 400 },
      danger: { seed: '#e87575', fillShade: 400 },
      success: '#5cb87f',
      warning: '#c9a13d',
      pro: '#a98bd9',
    },
    gray: {
      anchors: {
        'surface-0': BLACK,
        'surface-1': BLACK,
        'surface-2': BLACK,
        'surface-3': BLACK,
        'text-primary': SOFT_WHITE,
        'text-secondary': '#bdbdbd',
        'text-muted': '#8f8f8f',
      },
      // The base of every border, ring and hover fill in dark mode.
      stops: { 0: SOFT_WHITE },
    },
  },
})

// The ground under the whole window is the page color of the mode showing, so
// the translucent sidebar sits on pure black in dark mode instead of a grey.
const COLORS: ThemeSetArgs = { colors: theme, backdrop: { color: 'surface-0' } }

// The person's bubble has the page's color, so a thin outline marks it: near
// black on white, grey on black.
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
