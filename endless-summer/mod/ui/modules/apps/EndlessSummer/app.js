angular.module('beamng.apps').directive('endlessSummer', [function () {
  return {
    templateUrl: '/ui/modules/apps/EndlessSummer/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      scope.s = null
      scope.hidden = false
      scope.view = { page: 'weather' }
      scope.pages = [
        { id: 'weather', name: 'Weather', icon: 'M8.5 8.5a4 4 0 1 1 6.6 3M12 2.5v1.2M5.4 5.4l.9.9M3 11h1.4M18.6 5.4l-.9.9M7.5 20.5h9a3.6 3.6 0 0 0 .5-7.1A5 5 0 0 0 7.6 13a3.8 3.8 0 0 0-.1 7.5z' },
        { id: 'nature', name: 'Nature', icon: 'M12 21v-7M12 14c-5 0-7.5-2.6-7.5-6.2C4.5 5 7 3 12 3s7.5 2 7.5 4.8C19.5 11.4 17 14 12 14zM12 14l3-3.5M12 11L9.5 8.5' },
        { id: 'bridges', name: 'Bridges', icon: 'M2.5 9h19M2.5 13h19M5 9V5.5M12 9V5.5M19 9V5.5M4 19c0-7 7-7 7 0M13 19c0-7 7-7 7 0' },
        { id: 'jump', name: 'Jump', icon: 'M2.5 19h6l6-6M14.5 13v6M2.5 19v0M18 19h3.5M11 8c2.5-3.5 6-3.5 8.5.5M19.5 4.5v4h-4' },
        { id: 'roads', name: 'Roads', icon: 'M8 3L4 21M16 3l4 18M12 4v3M12 10.5v3M12 17v3' },
        { id: 'info', name: 'Info', icon: 'M4 20V11M10 20V4M16 20v-6M21 20H3' }
      ]
      // page: where it is. autumn: the label in autumn. only: the season it belongs to
      scope.switches = [
        { page: 'nature', key: 'terrain', label: 'Green ground', autumn: 'Golden ground' },
        { page: 'nature', key: 'rocks', label: 'Moss on rocks', autumn: 'Golden rocks' },
        { page: 'nature', key: 'plants', label: 'Green trees and bushes', autumn: 'Golden bushes' },
        { page: 'nature', key: 'swapTrees', label: 'Palms replace old trees', autumn: 'Autumn trees replace old' },
        { page: 'nature', key: 'flowers', label: 'Flowers' },
        { page: 'nature', key: 'beaches', label: 'Keep sandy beaches' },
        { page: 'roads', key: 'tracks', label: 'Tyre tracks on grass' },
        { page: 'weather', key: 'sky', label: 'Clear summer sky', autumn: 'Low sun and haze' },
        { page: 'weather', key: 'leaves', label: 'Falling leaves', only: 2 },
        { page: 'bridges', key: 'keep', label: 'Remember them' },
        { page: 'jump', key: 'mend', label: 'Repair cars at the start' },
        { page: 'jump', key: 'ring', label: 'Ring of fire' },
        { page: 'info', key: 'guard', label: 'Protect my FPS' }
      ]
      var levels = ['Off', 'Low', 'Medium', 'High']
      scope.sliders = [
        { page: 'nature', key: 'jungle', label: 'Palms and jungle', autumn: 'Autumn forest', names: levels },
        { page: 'nature', key: 'grass', label: 'Ground plants', names: levels },
        { page: 'jump', key: 'jumpCount', label: 'How many', names: [2, 4, 6, 8, 10, 12], values: [2, 4, 6, 8, 10, 12] },
        { page: 'jump', key: 'slow', label: 'Slow motion in the air', names: ['Off', '1/2', '1/4', '1/8'] },
        { page: 'roads', key: 'roads', label: 'Dirt roads', names: ['As is', 'Asphalt', 'Gravel', 'Soil'] },
        { page: 'roads', key: 'water', label: 'Rivers and water', names: ['As is', 'Lagoon', 'Blue', 'Green', 'Lava'] }
      ]
      // the numbers of DESIGNS in bridge.lua
      scope.bridges = [[4, 'Old stone'], [5, 'Red brick'], [3, 'Royal'], [1, 'Seaside'], [6, 'Timber'], [8, 'Japan garden'], [2, 'Racing'], [7, 'Night lights']].map(function (b) {
        return { id: b[0], name: b[1], style: { 'background-image': 'url(/ui/modules/apps/EndlessSummer/bridge_' + b[0] + '.jpg)' } }
      })

      // the kinds of jump.lua
      scope.jumps = [[1, 'Trains'], [2, 'Lorries']].map(function (j) {
        return { id: j[0], name: j[1], style: { 'background-image': 'url(/ui/modules/apps/EndlessSummer/jump_' + j[0] + '.jpg)' } }
      })
      scope.value = function (v, i) { return v.values ? v.values[i] : i }

      scope.label = function (x) { return scope.s.season === 2 && x.autumn || x.label }
      scope.shown = function (x) { return !x.only || x.only === scope.s.season }
      scope.trouble = function () {
        return scope.s.error || scope.s.needsReload || (scope.s.steps || []).some(function (f) { return f.off })
      }
      scope.status = function () {
        if (!scope.s) return 'Loading…'
        if (scope.s.busy) return 'Working: ' + scope.s.busy + '…'
        return (scope.s.season === 2 ? 'Autumn' : 'Summer') + (scope.s.enabled ? ' is on' : ' is off')
      }
      scope.set = function (key, value) {
        bngApi.engineLua('extensions.endlessSummer.set("' + key + '", ' + value + ')')
      }
      scope.hide = function () {
        bngApi.engineLua('extensions.endlessSummer.panel()')
      }
      scope.jumpHere = function () {
        bngApi.engineLua('extensions.endlessSummer.jumpHere()')
      }
      scope.jumpStart = function () {
        bngApi.engineLua('extensions.endlessSummer.jumpStart()')
      }
      scope.forget = function () {
        bngApi.engineLua('extensions.endlessSummer.forget()')
      }
      scope.noon = function () {
        bngApi.engineLua('extensions.endlessSummer.noon()')
      }
      scope.$on('EndlessSummerState', function (_, state) {
        scope.$evalAsync(function () { scope.s = state; scope.hidden = state.hidden })
      })
      scope.$on('EndlessSummerPanel', function (_, panel) {
        scope.$evalAsync(function () { scope.hidden = panel.hidden })
      })
      scope.$on('EndlessSummerTracks', function (_, now) {
        scope.$evalAsync(function () { scope.t = now })
      })
      // How far the jump went, or that the car is repaired, in big letters over the game. Not a part of the panel, so it also shows while that is hidden
      var board = null, timer = null
      function wipe() {
        clearTimeout(timer)
        if (board) board.remove()
        board = null
      }
      scope.$on('EndlessSummerJump', function (_, jump) {
        wipe()
        if (jump.flying) return
        board = document.createElement('div')
        board.className = 'endless-jump' + (jump.fixed ? ' fixed' : jump.landed ? '' : ' crash')
        ;(jump.fixed ? [['b', 'REPAIRED'], ['span', 'Good as new']] : [['b', jump.metres + ' M'], ['span', (jump.landed ? (jump.record ? 'New record' : 'Landed') : 'Crash') + ', ' + jump.speed + ' km/h']]).forEach(function (line) {
          var part = document.createElement(line[0])
          part.textContent = line[1]
          board.appendChild(part)
        })
        document.body.appendChild(board)
        timer = setTimeout(wipe, jump.fixed ? 2500 : 5000)
      })
      scope.$on('$destroy', wipe)
      bngApi.engineLua('extensions.endlessSummer.requestState()')
    }
  }
}])
