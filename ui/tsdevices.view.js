/*
 * Tailscale Devices - GL.iNet UI view for the ts-devices plugin.
 *
 * GL's router loads /views/gl-sdk4-ui-<view>.common.js with axios and eval()s
 * it; the value of the last expression is used as the page component. GL ships
 * the Vue 2 *runtime-only* build, so this view uses render functions (no
 * templates). It relies only on GL's global components (gl-title, gl-card,
 * gl-switch, gl-radio-group, gl-radio, gl-search-input), window.$request and
 * GL's theme CSS variables. All text is rendered as text nodes (escaped);
 * nothing is ever injected as HTML.
 */
(function () {
  'use strict';

  var STYLE_ID = 'ts-devices-view-style';
  var CSS = [
    '.tsd-wrapper{padding:20px 0}',
    '.tsd-wrapper .tsd-main{max-width:760px}',
    '.tsd-desc{display:flex;align-items:flex-start;font-size:14px;padding:14px 15px;background-color:var(--info-background);color:var(--info);border-radius:5px;line-height:1.5}',
    '.tsd-desc .iconfont{font-size:14px;margin-right:12px;margin-top:3px}',
    '.tsd-banner{margin-top:10px;font-size:14px;padding:12px 15px;border-radius:5px;line-height:1.5}',
    '.tsd-banner p+p{margin-top:4px}',
    '.tsd-banner.is-success{background-color:var(--secondary-background);color:var(--secondary)}',
    '.tsd-banner.is-warning{background-color:var(--warning-background);color:var(--warning)}',
    '.tsd-config{margin-top:6px}',
    '.tsd-config>li{min-height:50px;display:flex;align-items:center;justify-content:space-between;gap:16px;padding:14px 15px;border-bottom:1px solid var(--divider);font-size:14px}',
    '.tsd-config>li:last-child{border-bottom:none}',
    '.tsd-config .tsd-label{flex:1;color:var(--text-regular)}',
    '.tsd-config .tsd-hint{margin-top:4px;font-size:12px;color:var(--text-weak);line-height:1.4}',
    '.tsd-config .tsd-ctrl{flex-shrink:0;text-align:right}',
    // GL renders each radio as a full-width bordered option; lay them side by side
    '.tsd-wrapper .tsd-config .gl-radio-group-wrapper{display:flex;gap:8px;justify-content:flex-end}',
    '.tsd-wrapper .tsd-config .gl-radio-group-wrapper .gl-radio-wrapper{margin:0;min-width:112px}',
    '.tsd-head{display:flex;align-items:center;flex-wrap:wrap;gap:10px 16px;padding:4px 15px 12px;border-bottom:1px solid var(--divider)}',
    '.tsd-head h3{font-size:16px;font-weight:600;color:var(--text-regular);margin:0}',
    '.tsd-head .tsd-counts{flex:1;font-size:13px;color:var(--text-weak)}',
    '.tsd-head .tsd-search{width:220px;max-width:100%}',
    '.tsd-head .tsd-refresh{width:32px;height:32px;line-height:32px;text-align:center;border-radius:5px;color:var(--icon);cursor:pointer}',
    '.tsd-head .tsd-refresh:hover{background-color:var(--icon-active)}',
    '.tsd-off-note{margin:12px 15px 0;font-size:13px;color:var(--text-weak)}',
    '.tsd-devices>li{display:flex;align-items:center;justify-content:space-between;gap:12px;padding:12px 15px;border-bottom:1px solid var(--divider)}',
    '.tsd-devices>li:last-child{border-bottom:none}',
    '.tsd-devices>li.is-offline .tsd-name{color:var(--text-weak)}',
    '.tsd-info{min-width:0;flex:1}',
    '.tsd-name{display:flex;align-items:center;flex-wrap:wrap;gap:6px;font-size:14px;color:var(--text-regular);word-break:break-all}',
    '.tsd-meta{margin-top:3px;font-size:12px;color:var(--text-weak);word-break:break-all}',
    '.tsd-badge{display:inline-block;padding:0 6px;font-size:11px;line-height:18px;border-radius:9px;background-color:var(--background-badge);color:var(--text-weak);white-space:nowrap}',
    '.tsd-badge.is-warning{background-color:var(--warning-background);color:var(--warning)}',
    '.tsd-dev-ctrl{display:flex;align-items:center;gap:10px;flex-shrink:0}',
    '.tsd-policy{font-size:13px;min-width:62px;text-align:right;color:var(--text-weak)}',
    '.tsd-policy.is-tailscale{color:var(--secondary)}',
    '.tsd-policy small{display:block;font-size:11px;color:var(--text-hint)}',
    '.tsd-reset{font-size:12px;color:var(--primary);cursor:pointer;white-space:nowrap}',
    '.tsd-reset.is-hidden{visibility:hidden}',
    '.tsd-empty{padding:24px 15px;text-align:center;font-size:13px;color:var(--text-weak)}',
    '@media (max-width:600px){',
    '.tsd-config>li{flex-direction:column;align-items:flex-start}',
    '.tsd-config .tsd-ctrl{text-align:left}',
    '.tsd-head .tsd-search{width:100%}',
    '.tsd-devices>li{flex-wrap:wrap}',
    '.tsd-dev-ctrl{width:100%;justify-content:flex-end}',
    '}'
  ].join('');

  // GL's RPC validator only accepts [A-Za-z0-9 ._:#/-] in strings.
  function safeName(s) {
    return String(s || '').replace(/[^A-Za-z0-9 ._:#\/-]/g, '').slice(0, 48);
  }

  function call(method, params) {
    return window.$request('call', ['sid', 'ts-devices', method, params || {}], { timeout: 45000 });
  }

  return {
    name: 'TsDevices',

    data: function () {
      return {
        status: null,
        devices: [],
        loading: true,
        inflight: false,
        again: false,
        savingConfig: false,
        saving: {},
        search: '',
        timer: null
      };
    },

    computed: {
      enabled: function () { return !!(this.status && this.status.enabled); },
      exitNode: function () { return (this.status && this.status.health && this.status.health.exit_node) || {}; },
      filtered: function () {
        var q = this.search.trim().toLowerCase();
        if (!q) return this.devices;
        return this.devices.filter(function (d) {
          return (d.name + ' ' + d.mac + ' ' + d.ip).toLowerCase().indexOf(q) !== -1;
        });
      },
      counts: function () {
        var ts = 0, direct = 0;
        this.devices.forEach(function (d) {
          if (!d.on_lan) return;
          if (d.policy === 'tailscale') ts++; else direct++;
        });
        return { ts: ts, direct: direct };
      }
    },

    created: function () {
      if (!document.getElementById(STYLE_ID)) {
        var el = document.createElement('style');
        el.id = STYLE_ID;
        el.textContent = CSS;
        document.head.appendChild(el);
      }
      this.refresh();
      var self = this;
      this.timer = setInterval(function () {
        if (!self.inflight && !self.savingConfig && !Object.keys(self.saving).length && !document.hidden) self.refresh();
      }, 10000);
    },

    beforeDestroy: function () {
      clearInterval(this.timer);
      var el = document.getElementById(STYLE_ID);
      if (el) el.parentNode.removeChild(el);
    },

    methods: {
      // Devices and status load independently: the status check can take a few
      // seconds (it asks tailscaled), the device list should not wait for it.
      // Never overlap refreshes; one requested mid-flight runs right after.
      refresh: function () {
        var self = this;
        if (this.inflight) { this.again = true; return Promise.resolve(); }
        this.inflight = true;
        function ignore() { /* GL's $request already shows an error toast */ }
        var devices = call('get_devices').then(function (r) {
          self.devices = (r && r.devices) || [];
        }).catch(ignore).then(function () { self.loading = false; });
        var status = call('get_status').then(function (r) {
          self.status = r || null;
        }).catch(ignore);
        return Promise.all([devices, status]).then(function () {
          self.inflight = false;
          if (self.again) { self.again = false; return self.refresh(); }
        });
      },

      report: function (res) {
        if (res && res.err_msg && this.$message) this.$message.error(res.err_msg);
      },

      setConfig: function (key, value) {
        var self = this, params = {};
        params[key] = value;
        this.$set(this.status, key, value);
        this.savingConfig = true;
        return call('set_config', params).then(function (res) { self.report(res); })
          .catch(function () {})
          .then(function () { self.savingConfig = false; return self.refresh(); });
      },

      setDevice: function (dev, policy) {
        var self = this, params = { mac: dev.mac, policy: policy };
        var name = safeName(dev.name);
        if (name && policy !== 'default') params.name = name;
        this.$set(this.saving, dev.mac, true);
        if (policy !== 'default') { dev.policy = policy; dev.explicit = true; }
        return call('set_device', params).then(function (res) { self.report(res); })
          .catch(function () {})
          .then(function () { self.$delete(self.saving, dev.mac); return self.refresh(); });
      }
    },

    render: function (h) {
      var self = this;
      var st = this.status;

      function sw(value, onChange, disabled) {
        return h('gl-switch', {
          attrs: { size: 'small', disabled: !!disabled },
          model: { value: value, callback: onChange, expression: 'value' }
        });
      }

      function row(label, hint, control) {
        return h('li', [
          h('div', { staticClass: 'tsd-label' }, [label, hint ? h('div', { staticClass: 'tsd-hint' }, hint) : null]),
          h('div', { staticClass: 'tsd-ctrl' }, [control])
        ]);
      }

      // ---- status banner
      var banner = null;
      if (st) {
        if (st.healthy) {
          var en = this.exitNode;
          banner = h('div', { staticClass: 'tsd-banner is-success' }, [
            h('p', 'Exit node ' + (en.name || en.ip) + (en.name ? ' (' + en.ip + ')' : '') + ' is online. All routing checks passed.')
          ]);
        } else if (st.warnings && st.warnings.length) {
          banner = h('div', { staticClass: 'tsd-banner is-warning' },
            st.warnings.map(function (w) { return h('p', w); }));
        }
      }

      // ---- settings card
      var settings = st ? h('ul', { staticClass: 'tsd-config' }, [
        row('Per-device control',
          'When off, every device follows Tailscale\'s normal routing.',
          sw(st.enabled, function (v) { self.setConfig('enabled', v); }, this.savingConfig)),
        row('Devices without a choice use',
          'Applies to new devices and to devices you reset.',
          h('gl-radio-group', {
            attrs: { size: 'small', disabled: this.savingConfig || !st.enabled },
            model: { value: st.default_policy, callback: function (v) { self.setConfig('default_policy', v); }, expression: 'value' }
          }, [
            h('gl-radio', { attrs: { label: 'tailscale' } }, 'Tailscale'),
            h('gl-radio', { attrs: { label: 'direct' } }, 'Direct')
          ])),
        row('Direct devices can reach the tailnet',
          'Lets Direct devices reach your other Tailscale devices and subnet routes.',
          sw(st.tailnet_access, function (v) { self.setConfig('tailnet_access', v); }, this.savingConfig || !st.enabled)),
        row('Router traffic skips the exit node',
          'Includes the router\'s DNS lookups, which every device relies on.',
          sw(st.router_direct, function (v) { self.setConfig('router_direct', v); }, this.savingConfig || !st.enabled)),
        row('Kill switch',
          this.exitNode.configured
            ? 'If the exit node route goes away, block Tailscale devices instead of using the regular internet.'
            : 'Needs an exit node set on the Tailscale page.',
          sw(st.killswitch, function (v) { self.setConfig('killswitch', v); },
            this.savingConfig || !st.enabled || !this.exitNode.configured))
      ]) : null;

      // ---- devices card
      var list;
      if (this.loading) {
        list = h('div', { staticClass: 'tsd-empty' }, 'Loading devices…');
      } else if (!this.filtered.length) {
        list = h('div', { staticClass: 'tsd-empty' }, this.search ? 'No device matches your search.' : 'No devices found.');
      } else {
        list = h('ul', { staticClass: 'tsd-devices' }, this.filtered.map(function (d) {
          var busy = !!self.saving[d.mac];
          var controllable = self.enabled && d.on_lan;
          var badges = [];
          if (!d.online) badges.push(h('span', { staticClass: 'tsd-badge' }, 'Offline'));
          if (d.private_mac) {
            badges.push(h('span', {
              staticClass: 'tsd-badge is-warning',
              attrs: { title: 'This device uses a private (randomised) Wi-Fi address. If the address changes, the device falls back to the default choice.' }
            }, 'Private address'));
          }
          if (!d.on_lan) badges.push(h('span', { staticClass: 'tsd-badge', attrs: { title: 'Only devices on the main LAN can be controlled.' } }, 'Not on LAN'));
          var meta = [d.mac, d.ip, d.iface].filter(Boolean).join(' · ');
          var isTs = d.policy === 'tailscale';
          return h('li', { key: d.mac, class: { 'is-offline': !d.online } }, [
            h('div', { staticClass: 'tsd-info' }, [
              h('div', { staticClass: 'tsd-name' }, [h('span', d.name || 'Unknown device')].concat(badges)),
              h('div', { staticClass: 'tsd-meta' }, meta)
            ]),
            h('div', { staticClass: 'tsd-dev-ctrl' }, [
              h('span', {
                staticClass: 'tsd-reset',
                class: { 'is-hidden': !d.explicit || !controllable },
                attrs: { title: 'Follow the default choice again' },
                on: { click: function () { if (!busy) self.setDevice(d, 'default'); } }
              }, 'Reset'),
              h('span', { staticClass: 'tsd-policy', class: { 'is-tailscale': isTs } }, [
                isTs ? 'Tailscale' : 'Direct',
                h('small', d.explicit ? 'chosen' : 'default')
              ]),
              sw(isTs, function (v) { self.setDevice(d, v ? 'tailscale' : 'direct'); }, busy || !controllable)
            ])
          ]);
        }));
      }

      return h('div', { staticClass: 'tsd-wrapper' }, [
        h('gl-title', { attrs: { title: 'Tailscale Devices' } }),
        h('gl-card', [
          h('div', { staticClass: 'tsd-main' }, [
            h('div', { staticClass: 'tsd-desc' }, [
              h('span', { staticClass: 'iconfont icon-info' }),
              h('p', 'Choose which devices send their internet traffic through your Tailscale exit node. ' +
                'Devices set to Direct use your regular internet connection. Changes apply immediately.')
            ]),
            banner,
            settings || h('div', { staticClass: 'tsd-empty' }, 'Checking Tailscale status…')
          ])
        ]),
        h('gl-card', [
          h('div', { staticClass: 'tsd-main' }, [
            h('div', { staticClass: 'tsd-head' }, [
              h('h3', 'Devices'),
              h('span', { staticClass: 'tsd-counts' },
                this.loading ? '' : this.counts.ts + ' via Tailscale · ' + this.counts.direct + ' direct'),
              h('gl-search-input', {
                staticClass: 'tsd-search',
                attrs: { placeholder: 'Search name, MAC or IP' },
                model: { value: this.search, callback: function (v) { self.search = v; }, expression: 'search' }
              }),
              h('span', {
                staticClass: 'tsd-refresh iconfont icon-redo-alt',
                attrs: { title: 'Refresh' },
                on: { click: function () { self.refresh(); } }
              })
            ]),
            st && !st.enabled ? h('p', { staticClass: 'tsd-off-note' }, 'Per-device control is off, so these choices are saved but not applied.') : null,
            list
          ])
        ])
      ]);
    }
  };
})()
