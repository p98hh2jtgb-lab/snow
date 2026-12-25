angular.module('beamng.apps').directive('threeRoads', [function () {
  return {
    templateUrl: '/ui/modules/apps/ThreeRoads/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      var here = '/ui/modules/apps/ThreeRoads/'
      scope.s = null
      scope.hidden = false
      // the levels of util.LEVELS in threeRoads.lua, with their pictures and their chaser
      scope.levels = [
        { id: 1, name: 'Easy', style: { 'background-image': 'url(' + here + 'level_1.jpg)' } },
        { id: 2, name: 'Normal', style: { 'background-image': 'url(' + here + 'level_2.jpg)' } },
        { id: 3, name: 'Hard', style: { 'background-image': 'url(' + here + 'level_3.jpg)' } }
      ]
      scope.chaser = { beach: 'Beach Ball', wreck: 'Wrecking Ball', boulder: 'Boulder' }

      scope.status = function () {
        if (!scope.s) return 'Loading…'
        if (scope.s.busy) return scope.s.waiting ? 'The trees are moving…' : 'Building the track…'
        return scope.s.enabled ? 'Is on' : 'Is off'
      }
      scope.set = function (key, value) {
        bngApi.engineLua('extensions.threeRoads.set("' + key + '", ' + value + ')')
      }
      // one of the buttons: buildHere, toStart, toggle, panel
      scope.run = function (what) {
        bngApi.engineLua('extensions.threeRoads.' + what + '()')
      }
      scope.hide = function () { scope.run('panel') }
      scope.$on('ThreeRoadsState', function (_, state) {
        scope.$evalAsync(function () { scope.s = state; scope.hidden = state.hidden })
      })
      scope.$on('ThreeRoadsPanel', function (_, panel) {
        scope.$evalAsync(function () { scope.hidden = panel.hidden })
      })

      // Big things over the game. Not a part of the panel, so they also show while that is hidden
      function board() {
        var it = null, timer = null
        function wipe() {
          clearTimeout(timer)
          if (it) it.remove()
          it = null
        }
        return { wipe: wipe, show: function (name, children, time) {
          wipe()
          it = document.createElement('div')
          it.className = name
          children.forEach(function (c) { it.appendChild(c) })
          document.body.appendChild(it)
          timer = setTimeout(wipe, time)
        } }
      }
      function text(tag, words) {
        var e = document.createElement(tag)
        e.textContent = words
        return e
      }
      // How far the jump went
      var far = board()
      scope.$on('ThreeRoadsJump', function (_, jump) {
        if (jump.flying) return far.wipe()
        far.show('three-jump' + (jump.landed ? '' : ' crash'), [text('b', jump.metres + ' M'),
          text('span', (jump.landed ? (jump.record ? 'New record' : 'Landed') : 'Crash') + ', ' + jump.speed + ' km/h')], 5000)
      })
      scope.$on('$destroy', function () { far.wipe() })
      bngApi.engineLua('extensions.threeRoads.requestState()')
    }
  }
}])
