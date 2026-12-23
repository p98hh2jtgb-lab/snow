angular.module('beamng.apps').directive('endlessSummer', [function () {
  return {
    templateUrl: '/ui/modules/apps/EndlessSummer/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      scope.s = null
      scope.seasons = [{ id: 1, name: 'Summer' }, { id: 2, name: 'Autumn' }]
      // autumn: the label in autumn
      scope.switches = [
        { key: 'terrain', label: 'Green ground', autumn: 'Golden ground' },
        { key: 'rocks', label: 'Moss on rocks', autumn: 'Golden rocks' },
        { key: 'beaches', label: 'Keep sandy beaches' },
        { key: 'flowers', label: 'Flowers' },
        { key: 'plants', label: 'Green trees and bushes', autumn: 'Golden bushes' },
        { key: 'swapTrees', label: 'Palms replace old trees', autumn: 'Autumn trees replace old' },
        { key: 'tracks', label: 'Tyre tracks on grass' },
        { key: 'sky', label: 'Clear summer sky', autumn: 'Low sun and haze' },
        { key: 'leaves', label: 'Falling leaves', only: 2 },
        { key: 'keep', label: 'Keep bridges I placed' },
        { key: 'guard', label: 'Protect my FPS' }
      ]
      var levels = ['Off', 'Low', 'Medium', 'High']
      scope.sliders = [
        { key: 'roads', label: 'Dirt roads', names: ['As is', 'Asphalt', 'Gravel', 'Soil'] },
        { key: 'water', label: 'Rivers and water', names: ['As is', 'Lagoon', 'Blue', 'Green', 'Lava'] },
        { key: 'bridge', label: 'The bridge under my car', names: ['As is', 'Red towers', 'Racing', 'White arches', 'Old stone'] },
        { key: 'jungle', label: 'Palms and jungle', autumn: 'Autumn forest', names: levels },
        { key: 'grass', label: 'Ground plants', names: levels }
      ]

      scope.label = function (x) { return scope.s.season === 2 && x.autumn || x.label }
      scope.shown = function (x) { return !x.only || x.only === scope.s.season }
      scope.set = function (key, value) {
        bngApi.engineLua('extensions.endlessSummer.set("' + key + '", ' + value + ')')
      }
      scope.forget = function () {
        bngApi.engineLua('extensions.endlessSummer.forget()')
      }
      scope.noon = function () {
        bngApi.engineLua('extensions.endlessSummer.noon()')
      }
      scope.$on('EndlessSummerState', function (_, state) {
        scope.$evalAsync(function () { scope.s = state })
      })
      scope.$on('EndlessSummerTracks', function (_, now) {
        scope.$evalAsync(function () { scope.t = now })
      })
      bngApi.engineLua('extensions.endlessSummer.requestState()')
    }
  }
}])
