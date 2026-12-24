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
        { page: 'nature', key: 'tracks', label: 'Tyre tracks on grass' },
        { page: 'weather', key: 'sky', label: 'Clear summer sky', autumn: 'Low sun and haze' },
        { page: 'weather', key: 'leaves', label: 'Falling leaves', only: 2 },
        { page: 'info', key: 'guard', label: 'Protect my FPS' }
      ]
      var levels = ['Off', 'Low', 'Medium', 'High']
      scope.sliders = [
        { page: 'nature', key: 'jungle', label: 'Palms and jungle', autumn: 'Autumn forest', names: levels },
        { page: 'nature', key: 'grass', label: 'Ground plants', names: levels },
        { page: 'nature', key: 'water', label: 'Rivers and water', names: ['As is', 'Lagoon', 'Blue', 'Green', 'Lava'] }
      ]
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
      bngApi.engineLua('extensions.endlessSummer.requestState()')
    }
  }
}])
