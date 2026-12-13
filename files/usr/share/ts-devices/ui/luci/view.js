/* Tailscale Devices for LuCI: shared UI core + LuCI wrapper. Built by tools/build-ui.sh from ui/core/core.js and ui/luci/wrapper.js. */
'use strict';
'require view';
'require rpc';
'require ui';

var TsDevicesUI = 
/*
 * Tailscale Devices - shared UI core.
 *
 * Plain DOM, no framework, no host-specific code. A host wrapper (GL's admin
 * panel, LuCI) supplies the frame and the one thing that differs per host:
 *
 *   TsDevicesUI.mount(targets, options) -> { refresh(), destroy() }
 *
 *   targets.settings   element that receives the settings section
 *   targets.devices    element that receives the device list
 *   options.call       function (method, params) -> Promise of the method's
 *                      result. Methods: get_status, get_devices, set_device,
 *                      set_config. It reports its own transport errors (for
 *                      example with the host's toast); the core ignores a
 *                      rejected promise.
 *   options.notify     optional function (message) for errors the engine
 *                      returns (err_msg). Default: a message above the list.
 *   options.theme      optional map of CSS variables, e.g.
 *                      {'--tsd-text': 'var(--text-regular)'}, applied to both
 *                      targets so the page follows the host's colours. Text on
 *                      the tinted boxes uses --tsd-info-text, --tsd-success-text
 *                      and --tsd-warning-text when set (else the plain colours).
 *
 * All text goes in as text nodes; nothing is ever injected as HTML.
 * This file is a single expression that evaluates to the API above.
 */
(function () {
  'use strict';

  var STYLE_ID = 'ts-devices-core-style';
  var REFRESH_MS = 10000;

  var CSS = [
    // colours: defaults for a light page; hosts override them through options.theme
    '.tsd-root{--tsd-text:#333;--tsd-weak:#777;--tsd-hint:#999;--tsd-divider:#e5e5e5;--tsd-primary:#2b6cff;',
    '--tsd-success:#0a8f3f;--tsd-success-bg:#e8f6ee;--tsd-warning:#b35c00;--tsd-warning-bg:#fff3e0;',
    '--tsd-info:#2b6cff;--tsd-info-bg:#eaf1ff;--tsd-badge-bg:#eee;--tsd-hover:#f0f0f0;--tsd-switch-off:#c4c4c4;',
    'color:var(--tsd-text);font-size:14px}',
    '.tsd-root *{box-sizing:border-box}',
    '.tsd-root button{font:inherit}',
    '.tsd-desc{display:flex;align-items:flex-start;gap:12px;padding:14px 15px;background-color:var(--tsd-info-bg);color:var(--tsd-info-text,var(--tsd-info));border-radius:5px;line-height:1.5}',
    '.tsd-desc .tsd-i{flex-shrink:0;width:15px;height:15px;margin-top:3px;border:1.5px solid currentColor;border-radius:50%;font-size:10px;line-height:12px;text-align:center;font-weight:700;font-style:normal}',
    '.tsd-desc p{margin:0}',
    '.tsd-banner{margin-top:10px;padding:12px 15px;border-radius:5px;line-height:1.5}',
    '.tsd-banner p{margin:0}',
    '.tsd-banner p+p{margin-top:4px}',
    '.tsd-banner.is-success{background-color:var(--tsd-success-bg);color:var(--tsd-success-text,var(--tsd-success))}',
    '.tsd-banner.is-warning{background-color:var(--tsd-warning-bg);color:var(--tsd-warning-text,var(--tsd-warning))}',
    '.tsd-banner.is-error{background-color:var(--tsd-warning-bg);color:var(--tsd-warning-text,var(--tsd-warning))}',
    '.tsd-config{margin:6px 0 0;padding:0;list-style:none}',
    '.tsd-config>li{min-height:50px;display:flex;align-items:center;justify-content:space-between;gap:16px;padding:14px 15px;border-bottom:1px solid var(--tsd-divider)}',
    '.tsd-config>li:last-child{border-bottom:none}',
    '.tsd-label{flex:1}',
    '.tsd-hint{margin-top:4px;font-size:12px;color:var(--tsd-weak);line-height:1.4}',
    '.tsd-ctrl{flex-shrink:0;text-align:right}',
    '.tsd-switch{position:relative;width:34px;height:20px;padding:0;border:0;border-radius:10px;background:var(--tsd-switch-off);cursor:pointer;transition:background .15s;flex-shrink:0}',
    '.tsd-switch .tsd-knob{position:absolute;top:2px;left:2px;width:16px;height:16px;border-radius:50%;background:#fff;transition:left .15s}',
    '.tsd-switch.is-on{background:var(--tsd-primary)}',
    '.tsd-switch.is-on .tsd-knob{left:16px}',
    '.tsd-switch:disabled{opacity:.5;cursor:not-allowed}',
    '.tsd-switch:focus-visible,.tsd-seg button:focus-visible,.tsd-reset:focus-visible,.tsd-refresh:focus-visible{outline:2px solid var(--tsd-primary);outline-offset:2px}',
    '.tsd-seg{display:inline-flex;gap:8px;justify-content:flex-end}',
    '.tsd-seg button{min-width:112px;padding:6px 12px;border:1px solid var(--tsd-divider);border-radius:5px;background:transparent;color:var(--tsd-text);cursor:pointer}',
    '.tsd-seg button.is-on{border-color:var(--tsd-primary);color:var(--tsd-primary)}',
    '.tsd-seg button:disabled{opacity:.5;cursor:not-allowed}',
    '.tsd-head{display:flex;align-items:center;flex-wrap:wrap;gap:10px 16px;padding:4px 15px 12px;border-bottom:1px solid var(--tsd-divider)}',
    '.tsd-head h3{margin:0;font-size:16px;font-weight:600;color:var(--tsd-text)}',
    '.tsd-counts{flex:1;font-size:13px;color:var(--tsd-weak)}',
    '.tsd-search{width:220px;max-width:100%;padding:6px 10px;border:1px solid var(--tsd-divider);border-radius:5px;background:transparent;color:var(--tsd-text);font:inherit}',
    '.tsd-refresh{width:32px;height:32px;padding:0;border:0;border-radius:5px;background:transparent;color:var(--tsd-weak);font-size:18px;line-height:32px;cursor:pointer}',
    '.tsd-refresh:hover{background-color:var(--tsd-hover)}',
    '.tsd-off-note{margin:12px 15px 0;font-size:13px;color:var(--tsd-weak)}',
    '.tsd-devices{margin:0;padding:0;list-style:none}',
    '.tsd-devices>li{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:12px 15px;border-bottom:1px solid var(--tsd-divider)}',
    '.tsd-devices>li:last-child{border-bottom:none}',
    '.tsd-devices>li.is-offline .tsd-name{color:var(--tsd-weak)}',
    '.tsd-info{min-width:0;flex:1}',
    '.tsd-name{display:flex;align-items:center;flex-wrap:wrap;gap:6px;word-break:break-all}',
    '.tsd-meta{margin-top:3px;font-size:12px;color:var(--tsd-weak);word-break:break-all}',
    '.tsd-badge{display:inline-block;padding:0 6px;font-size:11px;line-height:18px;border-radius:9px;background-color:var(--tsd-badge-bg);color:var(--tsd-weak);white-space:nowrap}',
    '.tsd-badge.is-warning{background-color:var(--tsd-warning-bg);color:var(--tsd-warning-text,var(--tsd-warning))}',
    '.tsd-dev-ctrl{display:flex;align-items:center;gap:10px;flex-shrink:0}',
    '.tsd-policy{min-width:62px;font-size:13px;text-align:right;color:var(--tsd-weak)}',
    '.tsd-policy.is-tailscale{color:var(--tsd-success)}',
    '.tsd-policy small{display:block;font-size:11px;color:var(--tsd-hint)}',
    '.tsd-reset{padding:0;border:0;background:transparent;font-size:12px;color:var(--tsd-primary);cursor:pointer;white-space:nowrap}',
    '.tsd-reset.is-hidden{visibility:hidden}',
    '.tsd-empty{padding:24px 15px;text-align:center;font-size:13px;color:var(--tsd-weak)}',
    '@media (max-width:600px){',
    '.tsd-config>li{flex-direction:column;align-items:flex-start}',
    '.tsd-ctrl{text-align:left}',
    '.tsd-search{width:100%}',
    '.tsd-devices>li{flex-wrap:wrap}',
    '.tsd-dev-ctrl{width:100%;justify-content:flex-end}',
    '}'
  ].join('');

  // ---- tiny DOM helpers
  // h(tag, {class, title, attrs, on, text}, [children]); children may be strings, nodes, null
  function h(tag, props, kids) {
    var el = document.createElement(tag);
    props = props || {};
    if (props.class) el.className = props.class;
    if (props.title) el.title = props.title;
    if (props.text != null) el.textContent = props.text;
    Object.keys(props.attrs || {}).forEach(function (k) { el.setAttribute(k, props.attrs[k]); });
    Object.keys(props.on || {}).forEach(function (k) { el.addEventListener(k, props.on[k]); });
    (kids || []).forEach(function (k) {
      if (k == null || k === false) return;
      el.appendChild(typeof k === 'string' ? document.createTextNode(k) : k);
    });
    return el;
  }
  function clear(node) { while (node.firstChild) node.removeChild(node.firstChild); }
  function replace(node, kids) { clear(node); kids.forEach(function (k) { if (k) node.appendChild(k); }); }

  function mount(targets, options) {
    var call = options.call;
    var S = { status: null, devices: [], loading: true, inflight: false, again: false,
              savingConfig: false, saving: {}, search: '' };
    var sig = {};
    var timer = null;
    var destroyed = false;
    var errTimer = null;

    // ---- styles and theme
    var style = document.getElementById(STYLE_ID);
    var ownStyle = !style;
    if (ownStyle) {
      style = document.createElement('style');
      style.id = STYLE_ID;
      style.textContent = CSS;
      document.head.appendChild(style);
    }
    [targets.settings, targets.devices].forEach(function (t) {
      t.classList.add('tsd-root');
      Object.keys(options.theme || {}).forEach(function (k) { t.style.setProperty(k, options.theme[k]); });
    });

    // ---- widgets
    function sw(value, onChange, disabled, label) {
      var b = h('button', {
        class: 'tsd-switch' + (value ? ' is-on' : ''),
        attrs: { type: 'button', role: 'switch', 'aria-checked': value ? 'true' : 'false', 'aria-label': label }
      }, [h('span', { class: 'tsd-knob' })]);
      b.disabled = !!disabled;
      b.addEventListener('click', function () { onChange(!value); });
      return b;
    }

    function seg(value, options, onChange, disabled) {
      return h('div', { class: 'tsd-seg', attrs: { role: 'radiogroup' } }, options.map(function (o) {
        var b = h('button', {
          class: value === o[0] ? 'is-on' : '',
          attrs: { type: 'button', role: 'radio', 'aria-checked': value === o[0] ? 'true' : 'false' },
          text: o[1]
        });
        b.disabled = !!disabled;
        b.addEventListener('click', function () { if (value !== o[0]) onChange(o[0]); });
        return b;
      }));
    }

    // ---- static frame
    var banner = h('div');
    var errorBox = h('div');
    var settingsList = h('div');
    var counts = h('span', { class: 'tsd-counts' });
    var offNote = h('div');
    var list = h('div');
    var search = h('input', {
      class: 'tsd-search',
      attrs: { type: 'search', placeholder: 'Search name, MAC or IP', 'aria-label': 'Search devices' },
      on: { input: function () { S.search = search.value; renderList(); } }
    });
    var refreshBtn = h('button', {
      class: 'tsd-refresh', title: 'Refresh', text: '↻',
      attrs: { type: 'button', 'aria-label': 'Refresh' },
      on: { click: function () { refresh(); } }
    });
    targets.settings.appendChild(h('div', { class: 'tsd-desc' }, [
      h('i', { class: 'tsd-i', text: 'i' }),
      h('p', { text: 'Choose which devices send their internet traffic through your Tailscale exit node. ' +
        'Devices set to Direct use your regular internet connection. Changes apply immediately.' })
    ]));
    targets.settings.appendChild(errorBox);
    targets.settings.appendChild(banner);
    targets.settings.appendChild(settingsList);
    targets.devices.appendChild(h('div', { class: 'tsd-head' }, [h('h3', { text: 'Devices' }), counts, search, refreshBtn]));
    targets.devices.appendChild(offNote);
    targets.devices.appendChild(list);

    // ---- errors the engine returns
    function notify(msg) {
      if (options.notify) { options.notify(msg); return; }
      replace(errorBox, [h('div', { class: 'tsd-banner is-error' }, [h('p', { text: msg })])]);
      clearTimeout(errTimer);
      errTimer = setTimeout(function () { clear(errorBox); }, 8000);
    }
    function report(res) { if (res && res.err_msg) notify(res.err_msg); }

    // ---- data
    // Devices and status load independently: the status check can take a few
    // seconds (it asks tailscaled), the device list should not wait for it.
    // Refreshes never overlap; one requested mid-flight runs right after.
    function refresh() {
      if (destroyed) return Promise.resolve();
      if (S.inflight) { S.again = true; return Promise.resolve(); }
      S.inflight = true;
      var devices = call('get_devices').then(function (r) {
        // a failed call returns {err_msg}: keep showing the last good list
        // an answer that was already on its way when the user changed a device
        // must not undo that change: keep the local copy of devices being saved
        if (r && !r.err_msg) {
          var local = {};
          S.devices.forEach(function (d) { if (S.saving[d.mac]) local[d.mac] = d; });
          S.devices = (r.devices || []).map(function (d) { return local[d.mac] || d; });
        }
      }).catch(function () {}).then(function () { S.loading = false; renderList(); });
      var status = call('get_status').then(function (r) {
        if (r && !r.err_msg && !S.savingConfig) S.status = r;
        renderSettings(); renderList();
      }).catch(function () {});
      return Promise.all([devices, status]).then(function () {
        S.inflight = false;
        if (S.again) { S.again = false; return refresh(); }
      });
    }

    function setConfig(key, value) {
      var params = {};
      params[key] = value;
      S.status[key] = value;
      S.savingConfig = true;
      renderSettings(); renderList();
      return call('set_config', params).then(report).catch(function () {})
        .then(function () { S.savingConfig = false; return refresh(); });
    }

    function setDevice(dev, policy) {
      // the row was drawn from an earlier answer: act on the current copy
      dev = S.devices.filter(function (d) { return d.mac === dev.mac; })[0] || dev;
      var params = { mac: dev.mac, policy: policy };
      if (dev.name && policy !== 'default') params.name = dev.name;
      S.saving[dev.mac] = true;
      if (policy !== 'default') { dev.policy = policy; dev.explicit = true; }
      renderList();
      return call('set_device', params).then(report).catch(function () {})
        .then(function () { delete S.saving[dev.mac]; return refresh(); });
    }

    // ---- rendering; a section is rebuilt only when its inputs changed
    function changed(name, value) {
      var s = JSON.stringify(value);
      if (sig[name] === s) return false;
      sig[name] = s;
      return true;
    }

    function exitNode() { return (S.status && S.status.health && S.status.health.exit_node) || {}; }

    function renderSettings() {
      var st = S.status;
      if (!changed('settings', [st, S.savingConfig])) return;
      var en = exitNode();
      var ksAllowed = en.configured || (st && st.host === 'openwrt');
      var bn = null;
      if (st) {
        if (st.healthy) {
          bn = h('div', { class: 'tsd-banner is-success' }, [h('p', {
            text: 'Exit node ' + (en.name || en.ip) + (en.name ? ' (' + en.ip + ')' : '') + ' is online. All routing checks passed.' })]);
        } else if (st.warnings && st.warnings.length) {
          bn = h('div', { class: 'tsd-banner is-warning' }, st.warnings.map(function (w) { return h('p', { text: w }); }));
        }
      }
      replace(banner, [bn]);

      if (!st) { replace(settingsList, [h('div', { class: 'tsd-empty', text: 'Checking Tailscale status…' })]); return; }
      function row(label, hint, control) {
        return h('li', null, [
          h('div', { class: 'tsd-label' }, [label, hint ? h('div', { class: 'tsd-hint', text: hint }) : null]),
          h('div', { class: 'tsd-ctrl' }, [control])
        ]);
      }
      var busy = S.savingConfig, off = !st.enabled;
      replace(settingsList, [h('ul', { class: 'tsd-config' }, [
        row('Per-device control', 'When off, every device follows Tailscale\'s normal routing.',
          sw(st.enabled, function (v) { setConfig('enabled', v); }, busy, 'Per-device control')),
        row('Devices without a choice use', 'Applies to new devices and to devices you reset.',
          seg(st.default_policy, [['tailscale', 'Tailscale'], ['direct', 'Direct']],
            function (v) { setConfig('default_policy', v); }, busy || off)),
        row('Direct devices can reach the tailnet', 'Lets Direct devices reach your other Tailscale devices and subnet routes.',
          sw(st.tailnet_access, function (v) { setConfig('tailnet_access', v); }, busy || off, 'Direct devices can reach the tailnet')),
        row('Router traffic skips the exit node', 'Includes the router\'s DNS lookups, which every device relies on.',
          sw(st.router_direct, function (v) { setConfig('router_direct', v); }, busy || off, 'Router traffic skips the exit node')),
        // On GL the engine only turns the kill switch on once an exit node is
        // chosen; on plain OpenWrt it is on whenever asked for.
        row('Kill switch',
          ksAllowed ? 'If the exit node route goes away, block Tailscale devices instead of using the regular internet.'
                    : 'Needs an exit node set on ' + (en.where || 'the Tailscale page') + '.',
          sw(st.killswitch, function (v) { setConfig('killswitch', v); }, busy || off || !ksAllowed, 'Kill switch'))
      ])]);
    }

    function renderList() {
      var st = S.status, enabled = !!(st && st.enabled);
      var q = S.search.trim().toLowerCase();
      var shown = !q ? S.devices : S.devices.filter(function (d) {
        return ((d.name || '') + ' ' + d.mac + ' ' + d.ip).toLowerCase().indexOf(q) !== -1;
      });
      if (!changed('list', [S.devices, S.loading, S.search, S.saving, st ? enabled : null])) return;

      var ts = 0, direct = 0;
      S.devices.forEach(function (d) { if (d.on_lan) { if (d.policy === 'tailscale') ts++; else direct++; } });
      counts.textContent = S.loading ? '' : ts + ' via Tailscale · ' + direct + ' direct';
      replace(offNote, [st && !st.enabled ? h('p', { class: 'tsd-off-note', text: 'Per-device control is off, so these choices are saved but not applied.' }) : null]);

      if (S.loading) { replace(list, [h('div', { class: 'tsd-empty', text: 'Loading devices…' })]); return; }
      if (!shown.length) {
        replace(list, [h('div', { class: 'tsd-empty', text: S.search ? 'No device matches your search.' : 'No devices found.' })]);
        return;
      }
      replace(list, [h('ul', { class: 'tsd-devices' }, shown.map(function (d) {
        var busy = !!S.saving[d.mac], controllable = enabled && d.on_lan, isTs = d.policy === 'tailscale';
        var badges = [];
        if (!d.online) badges.push(h('span', { class: 'tsd-badge', text: 'Offline' }));
        if (d.private_mac) badges.push(h('span', { class: 'tsd-badge is-warning', text: 'Private address',
          title: 'This device uses a private (randomised) Wi-Fi address. If the address changes, the device falls back to the default choice.' }));
        if (!d.on_lan) badges.push(h('span', { class: 'tsd-badge', text: 'Not on LAN', title: 'Only devices on the main LAN can be controlled.' }));
        var reset = h('button', {
          class: 'tsd-reset' + (!d.explicit || !controllable ? ' is-hidden' : ''),
          title: 'Follow the default choice again', text: 'Reset', attrs: { type: 'button' },
          on: { click: function () { if (!busy) setDevice(d, 'default'); } }
        });
        return h('li', { class: d.online ? '' : 'is-offline' }, [
          h('div', { class: 'tsd-info' }, [
            h('div', { class: 'tsd-name' }, [h('span', { text: d.name || 'Unknown device' })].concat(badges)),
            h('div', { class: 'tsd-meta', text: [d.mac, d.ip, d.iface].filter(Boolean).join(' · ') })
          ]),
          h('div', { class: 'tsd-dev-ctrl' }, [
            reset,
            h('span', { class: 'tsd-policy' + (isTs ? ' is-tailscale' : '') }, [
              isTs ? 'Tailscale' : 'Direct', h('small', { text: d.explicit ? 'chosen' : 'default' })]),
            sw(isTs, function (v) { setDevice(d, v ? 'tailscale' : 'direct'); }, busy || !controllable,
              (d.name || d.mac) + ' uses Tailscale')
          ])
        ]);
      }))]);
    }

    renderSettings();
    renderList();
    refresh();
    timer = setInterval(function () {
      if (!S.inflight && !S.savingConfig && !Object.keys(S.saving).length && !document.hidden) refresh();
    }, REFRESH_MS);

    return {
      refresh: refresh,
      destroy: function () {
        destroyed = true;
        clearInterval(timer);
        clearTimeout(errTimer);
        [targets.settings, targets.devices].forEach(clear);
        if (ownStyle && style.parentNode) style.parentNode.removeChild(style);
      }
    };
  }

  return { mount: mount };
})()
;

/*
 * Tailscale Devices - LuCI wrapper for the shared UI core.
 *
 * A LuCI view: tools/build-ui.sh puts the 'require' lines in front, the core
 * in the middle, and this file after it; LuCI runs the result as a function
 * body, so it ends by returning the view class. It draws LuCI's own heading and
 * sections and hands the core two empty containers, plus the rpcd calls and
 * LuCI's theme colours.
 */

// method -> its arguments in the order rpc.declare takes them
var TSD_METHODS = {
	get_status: [],
	get_devices: [],
	set_device: [ 'mac', 'policy', 'name' ],
	set_config: [ 'enabled', 'default_policy', 'tailnet_access', 'router_direct', 'killswitch' ]
};

var tsdCalls = {};
Object.keys(TSD_METHODS).forEach(function (m) {
	tsdCalls[m] = rpc.declare({ object: 'ts-devices', method: m, params: TSD_METHODS[m] });
});

// show a failed call once a minute at most: the page polls every 10 seconds
var tsdLastError = 0;
function tsdCall(method, params) {
	params = params || {};
	var args = TSD_METHODS[method].map(function (k) { return params[k]; });
	return tsdCalls[method].apply(null, args).catch(function (e) {
		if (Date.now() - tsdLastError > 60000) {
			tsdLastError = Date.now();
			ui.addNotification(null, E('p', 'Tailscale Devices: ' + ((e && e.message) || e)), 'danger');
		}
		throw e;
	});
}

// the core's colours, taken from LuCI's theme variables (with fallbacks)
var TSD_THEME = {
	'--tsd-text': 'var(--text-color-high, var(--fg-color, #333))',
	'--tsd-weak': 'var(--text-color-medium, #777)',
	'--tsd-hint': 'var(--text-color-low, #999)',
	'--tsd-divider': 'var(--border-color-low, #ddd)',
	'--tsd-primary': 'var(--primary-color-high, #2b6cff)',
	'--tsd-success': 'var(--success-color-high, #0a8f3f)',
	'--tsd-warning': 'var(--error-color-high, #b35c00)',
	'--tsd-info': 'var(--primary-color-high, #2b6cff)',
	// tinted boxes: LuCI's own alert colours, with its matching text colour
	'--tsd-success-bg': 'var(--success-color-medium, #e8f6ee)',
	'--tsd-success-text': 'var(--on-success-color, #0a8f3f)',
	'--tsd-warning-bg': 'var(--warn-color-medium, var(--error-color-medium, #fff3e0))',
	'--tsd-warning-text': 'var(--on-warn-color, var(--on-error-color, #b35c00))',
	'--tsd-info-bg': 'var(--primary-color-medium, #eaf1ff)',
	'--tsd-info-text': 'var(--on-primary-color, #2b6cff)',
	'--tsd-badge-bg': 'var(--background-color-medium, #eee)',
	'--tsd-hover': 'var(--background-color-medium, #f0f0f0)',
	'--tsd-switch-off': 'var(--border-color-high, #c4c4c4)'
};

return view.extend({
	handleSaveApply: null,
	handleSave: null,
	handleReset: null,

	render: function () {
		var settings = E('div'), devices = E('div');
		TsDevicesUI.mount({ settings: settings, devices: devices }, {
			call: tsdCall,
			theme: TSD_THEME,
			notify: function (msg) { ui.addNotification(null, E('p', msg), 'danger'); }
		});
		return E('div', { 'class': 'cbi-map' }, [
			E('h2', {}, 'Tailscale Devices'),
			E('div', { 'class': 'cbi-section' }, [ settings ]),
			E('div', { 'class': 'cbi-section' }, [ devices ])
		]);
	}
});
