import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import LightningConfirm from 'lightning/confirm';
import getStatus from '@salesforce/apex/ControlCenterController.getStatus';
import checkAi from '@salesforce/apex/ControlCenterController.checkAi';
import setRunning from '@salesforce/apex/ControlCenterController.setRunning';
import saveInterval from '@salesforce/apex/ControlCenterController.setInterval';
import sendCommand from '@salesforce/apex/ControlCenterController.sendCommand';
import repair from '@salesforce/apex/ControlCenterController.repair';
import resetDemo from '@salesforce/apex/ControlCenterController.resetDemo';

const STATUS_REFRESH_MS = 5000;
const AI_REFRESH_MS = 30000;
const SPEEDS = [
    { label: 'Fast (3 s)', value: '3' },
    { label: 'Normal (10 s)', value: '10' },
    { label: 'Slow (30 s)', value: '30' }
];
const STATUS_CLASS = {
    Disponible: 'point point_available',
    'En charge': 'point point_charging',
    'Hors service': 'point point_broken'
};
const COMMAND_MESSAGES = {
    FAULT: 'will break down within a few seconds.',
    WEAR: 'is wearing out: its risk score climbs within about a minute.'
};

export default class VoltcareControlCenter extends LightningElement {
    status;
    aiOnline;
    busy = false;
    speeds = SPEEDS;
    now = Date.now();
    statusTimer;
    aiTimer;

    connectedCallback() {
        this.refresh();
        this.refreshAi();
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.statusTimer = window.setInterval(() => this.refresh(), STATUS_REFRESH_MS);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.aiTimer = window.setInterval(() => this.refreshAi(), AI_REFRESH_MS);
    }

    disconnectedCallback() {
        window.clearInterval(this.statusTimer);
        window.clearInterval(this.aiTimer);
    }

    async refresh() {
        try {
            this.status = await getStatus();
            this.now = Date.now();
        } catch (error) {
            this.toast('Could not load the status', this.message(error), 'error');
        }
    }

    async refreshAi() {
        try {
            this.aiOnline = await checkAi();
        } catch (error) {
            this.aiOnline = false;
        }
    }

    get loaded() {
        return Boolean(this.status);
    }

    get running() {
        return this.status?.running;
    }

    get simulatorLabel() {
        return this.running ? 'Running' : 'Paused';
    }

    get simulatorBadge() {
        return this.running ? 'badge badge_ok' : 'badge badge_idle';
    }

    get speed() {
        return String(this.status?.intervalSeconds ?? 10);
    }

    get lastEventText() {
        const at = this.status?.lastEventAt;
        if (!at) {
            return 'No event received yet';
        }
        const seconds = Math.max(0, Math.round((this.now - new Date(at).getTime()) / 1000));
        if (seconds < 90) {
            return `Last event ${seconds} s ago`;
        }
        return `Last event ${Math.round(seconds / 60)} min ago`;
    }

    // Running, but nothing arrived for three rounds: the simulator or the gateway is not started.
    get noEvents() {
        const at = this.status?.lastEventAt;
        if (!this.running) {
            return false;
        }
        const quietFor = at ? this.now - new Date(at).getTime() : Infinity;
        return quietFor > (this.status.intervalSeconds * 3 + 20) * 1000;
    }

    get aiLabel() {
        if (this.aiOnline === undefined) {
            return 'Checking…';
        }
        return this.aiOnline ? 'Online' : 'Offline';
    }

    get aiBadge() {
        return this.aiOnline ? 'badge badge_ok' : 'badge badge_alert';
    }

    get apiText() {
        const { apiUsed, apiLimit } = this.status || {};
        if (apiLimit == null) {
            return '—';
        }
        return `${(apiLimit - apiUsed).toLocaleString()} / ${apiLimit.toLocaleString()}`;
    }

    get apiLow() {
        const { apiUsed, apiLimit } = this.status || {};
        return apiLimit != null && apiLimit - apiUsed < apiLimit * 0.1;
    }

    get apiClass() {
        return this.apiLow ? 'figure figure_alert' : 'figure';
    }

    get points() {
        return (this.status?.points || []).map((point) => {
            const risk = point.riskScore;
            return {
                ...point,
                cardClass: STATUS_CLASS[point.status] || 'point',
                riskText: risk == null ? '—' : Math.round(risk),
                riskClass: risk == null ? 'risk' : risk > 70 ? 'risk risk_high' : risk >= 40 ? 'risk risk_watch' : 'risk risk_low',
                caseText: point.openCases === 1 ? '1 open Case' : `${point.openCases} open Cases`,
                riskCaseText: point.riskCaseId
                    ? `Case ${point.riskCaseNumber} opened at ${Math.round(point.riskCaseScore)}`
                    : null,
                riskCaseUrl: point.riskCaseId ? `/lightning/r/Case/${point.riskCaseId}/view` : null,
                broken: point.status === 'Hors service',
                url: `/lightning/r/Borne__c/${point.id}/view`
            };
        });
    }

    async handleStart() {
        await this.run(() => setRunning({ running: true }), 'Simulator started', 'It resumes within a few seconds.');
    }

    async handlePause() {
        await this.run(() => setRunning({ running: false }), 'Simulator paused', 'It stops sending events within a few seconds.');
    }

    async handleSpeed(event) {
        const seconds = Number(event.detail.value);
        await this.run(() => saveInterval({ seconds }), 'Speed changed', `One round of events every ${seconds} seconds.`);
    }

    async handleCommand(event) {
        const { id, name, command } = event.currentTarget.dataset;
        await this.run(() => sendCommand({ borneId: id, command }), name, COMMAND_MESSAGES[command]);
    }

    async handleRepair(event) {
        const { id, name } = event.currentTarget.dataset;
        await this.run(() => repair({ borneId: id }), name, 'Repaired: Cases closed and wear reset.');
    }

    async handleReset() {
        const confirmed = await LightningConfirm.open({
            label: 'Reset the demo',
            message:
                'This closes every Case on a charging point, ends every active session, ' +
                'and sets every point available with no risk history. Continue?',
            theme: 'warning'
        });
        if (confirmed) {
            await this.run(async () => {
                const closed = await resetDemo();
                return closed;
            }, 'Demo reset', 'Every charging point is available again.');
        }
    }

    async run(action, title, message) {
        this.busy = true;
        try {
            await action();
            this.toast(title, message, 'success');
            await this.refresh();
        } catch (error) {
            this.toast('Action failed', this.message(error), 'error');
        } finally {
            this.busy = false;
        }
    }

    message(error) {
        return error?.body?.message || error?.message || 'Unknown error';
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}
