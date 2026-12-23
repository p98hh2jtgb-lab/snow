angular.module('beamng.apps').directive('endlessSummer', [function () {
  return {
    templateUrl: '/ui/modules/apps/EndlessSummer/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      scope.s = null
      scope.switches = [
        { key: 'terrain', label: 'Green ground' },
        { key: 'rocks', label: 'Moss on rocks' },
        { key: 'beaches', label: 'Keep sandy beaches' },
        { key: 'flowers', label: 'Flowers' },
        { key: 'plants', label: 'Green trees and bushes' },
        { key: 'swapTrees', label: 'Palms replace old trees' },
        { key: 'tracks', label: 'Tyre tracks on grass' },
        { key: 'sky', label: 'Clear summer sky' },
        { key: 'guard', label: 'Protect my FPS' }
      ]
      var levels = ['Off', 'Low', 'Medium', 'High']
      scope.sliders = [
        { key: 'roads', label: 'Dirt roads', names: ['As is', 'Asphalt', 'Gravel', 'Soil'] },
        { key: 'water', label: 'Rivers and water', names: ['As is', 'Lagoon', 'Blue', 'Green', 'Lava'] },
        { key: 'jungle', label: 'Palms and jungle', names: levels },
        { key: 'grass', label: 'Ground plants', names: levels }
      ]

      scope.set = function (key, value) {
        bngApi.engineLua('extensions.endlessSummer.set("' + key + '", ' + value + ')')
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
