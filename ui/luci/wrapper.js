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
