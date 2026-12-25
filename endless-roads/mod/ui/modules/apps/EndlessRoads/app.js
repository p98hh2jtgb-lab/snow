angular.module('beamng.apps').directive('endlessRoads', [function () {
  return {
    templateUrl: '/ui/modules/apps/EndlessRoads/app.html',
    replace: true,
    restrict: 'EA',
    link: function (scope) {
      var here = '/ui/modules/apps/EndlessRoads/'
      scope.s = null
      scope.hidden = false
      scope.view = { page: 'bridges' }
      scope.pages = [
        { id: 'bridges', name: 'Bridges', icon: 'M2.5 9h19M2.5 13h19M5 9V5.5M12 9V5.5M19 9V5.5M4 19c0-7 7-7 7 0M13 19c0-7 7-7 7 0' },
        { id: 'jump', name: 'Jump', icon: 'M2.5 19h6l6-6M14.5 13v6M2.5 19v0M18 19h3.5M11 8c2.5-3.5 6-3.5 8.5.5M19.5 4.5v4h-4' },
        { id: 'roads', name: 'Roads', icon: 'M8 3L4 21M16 3l4 18M12 4v3M12 10.5v3M12 17v3' },
        { id: 'scene', name: 'Scene', icon: 'M2 19.5L9 7l4.2 7.2L15.8 10 22 19.5zM6.6 11.2l2.4 1.6 2.2-1.9M18.5 6.3a1.8 1.8 0 1 0 0-.1' },
        { id: 'info', name: 'Info', icon: 'M4 20V11M10 20V4M16 20v-6M21 20H3' }
      ]
      scope.switches = [
        { page: 'bridges', key: 'keep', label: 'Remember them' },
        { page: 'jump', key: 'mend', label: 'Repair cars at the start' },
        { page: 'jump', key: 'ring', label: 'Glowing ring to fly through' },
        { page: 'info', key: 'smoke', label: 'Smoke' },
        { page: 'info', key: 'guard', label: 'Protect my FPS' }
      ]
      scope.sliders = [
        { page: 'jump', key: 'jumpCount', label: 'How many', names: [1, 2, 4, 6, 8, 10, 12], values: [1, 2, 4, 6, 8, 10, 12] },
        { page: 'jump', key: 'slow', label: 'Slow motion in the air', names: ['Off', '1/2', '1/4', '1/8'] },
        { page: 'info', key: 'meadow', label: 'Grass', names: ['Full', 'Light', 'Lightest'], note: 'As thick as before near the car, but none further off than 32 m or 22 m. For the grass of the map and of Endless Summer.' }
      ]
      function tiles(file, list) {
        return list.map(function (t) { return { id: t[0], name: t[1], style: { 'background-image': 'url(' + here + file + t[0] + '.jpg)' } } })
      }
      // the numbers of DESIGNS in bridge.lua, of the kinds and TRACKS in jump.lua, of ROAD_LOOKS in endlessRoads.lua, of LANDS there
      scope.bridges = tiles('bridge_', [[4, 'Old stone'], [5, 'Red brick'], [3, 'Royal'], [1, 'Seaside'], [6, 'Timber'], [8, 'Japan garden'], [2, 'Racing'], [7, 'Night lights']])
      scope.jumps = tiles('jump_', [[1, 'Trains'], [2, 'Lorries']])
      scope.tracks = tiles('track_', [[1, 'Race track'], [2, 'Steel plates']])
      scope.roads = tiles('road_', [[1, 'Asphalt'], [2, 'Gravel'], [3, 'Soil'], [4, 'Mountain'], [5, 'Concrete'], [6, 'Cobbles']])
      scope.scenes = tiles('scene_', [[1, 'Red canyon'], [2, 'Snow peaks'], [3, 'Volcanoes'], [4, 'Golden dunes'], [5, 'Green mountains']])
      scope.value = function (v, i) { return v.values ? v.values[i] : i }
      scope.time = function (seconds) {
        seconds = Math.round(seconds || 0)
        return Math.floor(seconds / 60) + ':' + ('0' + seconds % 60).slice(-2)
      }

      scope.trouble = function () {
        return scope.s.error || scope.s.needsReload || (scope.s.steps || []).some(function (f) { return f.off })
      }
      scope.status = function () {
        if (!scope.s) return 'Loading…'
        if (scope.s.drive.recording) return 'Recording the drive…'
        if (scope.s.drive.busy) return 'Building the land…'
        if (scope.s.busy) return 'Working: ' + scope.s.busy + '…'
        return scope.s.enabled ? 'Is on' : 'Is off'
      }
      scope.set = function (key, value) {
        bngApi.engineLua('extensions.endlessRoads.set("' + key + '", ' + value + ')')
      }
      // one of the buttons: jumpHere, jumpStart, closeHere, forget, record, play, sceneStart, pin, pinBack, findCost
      scope.run = function (what) {
        bngApi.engineLua('extensions.endlessRoads.' + what + '()')
      }
      scope.hide = function () { scope.run('panel') }
      scope.$on('EndlessRoadsState', function (_, state) {
        state.drive = state.drive || {}
        scope.$evalAsync(function () { scope.s = state; scope.hidden = state.hidden })
      })
      scope.$on('EndlessRoadsPanel', function (_, panel) {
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
      // How far the jump went, or: the car is whole again
      var far = board()
      scope.$on('EndlessRoadsJump', function (_, jump) {
        if (jump.flying) return far.wipe()
        if (jump.fixed) return far.show('endless-jump fixed', [text('b', 'REPAIRED'), text('span', 'Good as new')], 2500)
        far.show('endless-jump' + (jump.landed ? '' : ' crash'), [text('b', jump.metres + ' M'),
          text('span', (jump.landed ? (jump.record ? 'New record' : 'Landed') : 'Crash') + ', ' + jump.speed + ' km/h')], 5000)
      })
      scope.$on('EndlessRoadsFinish', function () { far.show('endless-finish', [text('b', 'FINISH')], 4000) })
      scope.$on('$destroy', function () { far.wipe() })
      bngApi.engineLua('extensions.endlessRoads.requestState()')
    }
  }
}])
