import type { Register, ThemeSetArgs } from 'claude-code'

import { makeColors } from './make-colors.js'

// Pure black (#000000) behind every text: the page, cards, panels and menus all
// share it, so only the borders separate them. Text is white, then two greys that
// stay above 10:1 on black. Dark only: the app is held in dark mode.
const BLACK = '#000000'

const { theme, problems } = makeColors({
  label: 'Noir pur',
  only: 'dark',
  roles: { accent: '#6cb6ff', danger: '#ff6b6b', success: '#5fd38d', warning: '#f0b429', pro: '#c49bff' },
  dark: {
    gray: {
      anchors: {
        'surface-0': BLACK,
        'surface-1': BLACK,
        'surface-2': BLACK,
        'surface-3': BLACK,
        'text-primary': '#ffffff',
        'text-secondary': '#e0e0e0',
        'text-muted': '#b8b8b8',
      },
    },
  },
})

const COLORS: ThemeSetArgs = { colors: theme }

// The person's bubble is black like the page, so a thin grey outline marks it.
const LOOK: ThemeSetArgs = {
  ...COLORS,
  style: {
    UserMessage: { backgroundColor: BLACK, color: '#ffffff', borderColor: '#7c7c7c', borderWidth: 1 },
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
