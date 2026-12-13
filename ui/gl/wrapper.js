/*
 * Tailscale Devices - GL.iNet wrapper for the shared UI core.
 *
 * GL's router loads /views/gl-sdk4-ui-<view>.common.js with axios and eval()s
 * it; the value of the last expression is used as the page component. GL ships
 * the Vue 2 *runtime-only* build, so this uses a render function (no
 * templates). It draws GL's own title and cards and hands the shared core two
 * empty containers, plus GL's RPC call and GL's theme colours.
 *
 * This file is a function expression that takes the core: tools/build-ui.sh
 * joins it with ui/core/core.js into the one file GL serves.
 */
function (TsDevicesUI) {
  'use strict';

  var STYLE_ID = 'ts-devices-gl-style';
  var CSS = '.tsd-wrapper{padding:20px 0}.tsd-wrapper .tsd-main{max-width:760px}';

  // the core's colours, taken from GL's theme variables
  var THEME = {
    '--tsd-text': 'var(--text-regular)', '--tsd-weak': 'var(--text-weak)', '--tsd-hint': 'var(--text-hint)',
    '--tsd-divider': 'var(--divider)', '--tsd-primary': 'var(--primary)',
    '--tsd-success': 'var(--secondary)', '--tsd-success-bg': 'var(--secondary-background)',
    '--tsd-warning': 'var(--warning)', '--tsd-warning-bg': 'var(--warning-background)',
    '--tsd-info': 'var(--info)', '--tsd-info-bg': 'var(--info-background)',
    '--tsd-badge-bg': 'var(--background-badge)', '--tsd-hover': 'var(--icon-active)'
  };

  // GL's RPC validator only accepts [A-Za-z0-9 ._:#/-] in strings.
  function safeName(s) {
    return String(s || '').replace(/[^A-Za-z0-9 ._:#\/-]/g, '').slice(0, 48);
  }

  // $request shows GL's error toast itself when a call fails
  function call(method, params) {
    params = params || {};
    if (method === 'set_device' && 'name' in params) {
      params.name = safeName(params.name);
      if (!params.name) delete params.name;
    }
    return window.$request('call', ['sid', 'ts-devices', method, params], { timeout: 45000 });
  }

  return {
    name: 'TsDevices',

    mounted: function () {
      var self = this;
      if (!document.getElementById(STYLE_ID)) {
        var el = document.createElement('style');
        el.id = STYLE_ID;
        el.textContent = CSS;
        document.head.appendChild(el);
      }
      this.ui = TsDevicesUI.mount(
        { settings: this.$refs.settings, devices: this.$refs.devices },
        { call: call, theme: THEME, notify: function (msg) { if (self.$message) self.$message.error(msg); } });
    },

    beforeDestroy: function () {
      if (this.ui) this.ui.destroy();
      var el = document.getElementById(STYLE_ID);
      if (el) el.parentNode.removeChild(el);
    },

    render: function (h) {
      return h('div', { staticClass: 'tsd-wrapper' }, [
        h('gl-title', { attrs: { title: 'Tailscale Devices' } }),
        h('gl-card', [h('div', { staticClass: 'tsd-main', ref: 'settings' })]),
        h('gl-card', [h('div', { staticClass: 'tsd-main', ref: 'devices' })])
      ]);
    }
  };
}
