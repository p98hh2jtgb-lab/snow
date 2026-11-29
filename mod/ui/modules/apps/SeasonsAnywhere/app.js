angular.module('beamng.apps').directive('seasonsAnywhere', function () {
  return {
    restrict: 'EA', scope: true,
    template: `<section style="box-sizing:border-box;height:100%;overflow:auto;background:#19212d;color:#fff;padding:10px;border-radius:7px">
      <strong>Seasons Anywhere! · Preview</strong>
      <div style="display:flex;gap:4px;flex-wrap:wrap;margin:8px 0">
        <button ng-repeat="name in seasons" ng-click="select(name)" ng-style="state.season === name && {'background':'#ffad59'}"
          ng-attr-aria-pressed="{{state.season === name}}" style="text-transform:capitalize">{{name}}</button>
      </div>
      <label ng-if="state.season !== 'winter' && state.season !== 'off'">Intensity
        <input type="range" min="0" max="1" step="0.05" ng-model="state.intensity"
          ng-model-options="{debounce:300}" ng-change="intensity()">
      </label>
      <div><label><input type="checkbox" ng-model="state.auto" ng-change="auto()"> Auto-Cycle (12 s)</label></div>
      <small>{{state.status}}</small>
    </section>`,
    link: function (scope) {
      scope.seasons = ['spring', 'summer', 'autumn', 'winter', 'off'];
      scope.state = {season:'off', intensity:1, auto:false};
      const lua = cmd => bngApi.engineLua(`if extensions.seasonsAnywhere then extensions.seasonsAnywhere.${cmd} end`);
      scope.select = name => { if (scope.seasons.includes(name)) lua(`select('${name}')`); };
      scope.intensity = () => { const n = Number(scope.state.intensity); if (Number.isFinite(n)) lua(`setIntensity(${n})`); };
      scope.auto = () => lua(`setAuto(${scope.state.auto === true})`);
      scope.$on('SeasonsAnywhereState', (_, state) => scope.$evalAsync(() => { scope.state = state; }));
      lua('requestState()');
    }
  };
});
