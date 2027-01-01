import { LightningElement, api, wire } from 'lwc';
import { getRecord, getFieldValue, notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import HISTORY from '@salesforce/schema/Borne__c.Risk_Score_History__c';
import SCORE from '@salesforce/schema/Borne__c.Risk_Score__c';
import SCORED_AT from '@salesforce/schema/Borne__c.Risk_Score_Timestamp__c';
import MAINTAINED_AT from '@salesforce/schema/Borne__c.Last_Maintenance__c';

const FIELDS = [HISTORY, SCORE, SCORED_AT, MAINTAINED_AT];
const THRESHOLD = 70;
const WATCH = 40;
const REFRESH_MS = 20000;
// Chart area inside the SVG viewBox.
const WIDTH = 640;
const HEIGHT = 220;
const LEFT = 36;
const RIGHT = 12;
const TOP = 10;
const BOTTOM = 24;

const timeFormat = new Intl.DateTimeFormat(undefined, { hour: '2-digit', minute: '2-digit' });
const dateTimeFormat = new Intl.DateTimeFormat(undefined, { dateStyle: 'medium', timeStyle: 'short' });

function y(score) {
    return TOP + (1 - score / 100) * (HEIGHT - TOP - BOTTOM);
}

export default class BorneRiskTrend extends LightningElement {
    @api recordId;
    record;
    error;
    timer;

    @wire(getRecord, { recordId: '$recordId', fields: FIELDS })
    wiredRecord({ data, error }) {
        this.record = data;
        this.error = error;
    }

    connectedCallback() {
        // Scores arrive from a background job, so ask for fresh data regularly.
        this.timer = setInterval(() => {
            if (this.recordId) {
                notifyRecordUpdateAvailable([{ recordId: this.recordId }]);
            }
        }, REFRESH_MS);
    }

    disconnectedCallback() {
        clearInterval(this.timer);
    }

    get points() {
        const history = this.record ? getFieldValue(this.record, HISTORY) : null;
        if (!history) {
            return [];
        }
        return history
            .split('\n')
            .map((line) => {
                const [at, score] = line.split(';');
                return { at: new Date(at), score: Number(score) };
            })
            .filter((point) => !Number.isNaN(point.at.getTime()) && Number.isFinite(point.score));
    }

    get hasPoints() {
        return this.points.length > 0;
    }

    get score() {
        const value = this.record ? getFieldValue(this.record, SCORE) : null;
        return value === null || value === undefined ? null : Math.round(value);
    }

    get level() {
        const score = this.score;
        if (score === null) return { label: 'No score yet', css: 'level none' };
        if (score > THRESHOLD) return { label: 'High risk', css: 'level high' };
        if (score >= WATCH) return { label: 'Watch', css: 'level watch' };
        return { label: 'Low risk', css: 'level low' };
    }

    get trend() {
        const points = this.points;
        if (points.length < 2) return null;
        const last = points[points.length - 1];
        // Compare with the score about ten minutes earlier.
        const reference = points.find((point) => last.at - point.at <= 10 * 60000) || points[0];
        const change = Math.round(last.score - reference.score);
        if (Math.abs(change) < 3) return { text: 'Stable over 10 min', css: 'trend' };
        return change > 0
            ? { text: `+${change} in 10 min`, css: 'trend up' }
            : { text: `${change} in 10 min`, css: 'trend down' };
    }

    get scoredAt() {
        const value = this.record ? getFieldValue(this.record, SCORED_AT) : null;
        return value ? timeFormat.format(new Date(value)) : null;
    }

    get maintainedAt() {
        const value = this.record ? getFieldValue(this.record, MAINTAINED_AT) : null;
        return value ? dateTimeFormat.format(new Date(value)) : 'Never';
    }

    get chart() {
        const points = this.points;
        const first = points[0].at.getTime();
        const span = Math.max(points[points.length - 1].at.getTime() - first, 60000);
        const x = (at) => LEFT + ((at.getTime() - first) / span) * (WIDTH - LEFT - RIGHT);
        const coords = points.map((point) => ({ x: x(point.at), y: y(point.score), point }));
        const line = coords.map((c, i) => `${i ? 'L' : 'M'}${c.x.toFixed(1)},${c.y.toFixed(1)}`).join(' ');
        const bottom = y(0);
        return {
            line,
            area: `${line} L${coords[coords.length - 1].x.toFixed(1)},${bottom} L${coords[0].x.toFixed(1)},${bottom} Z`,
            dots: coords.map((c, i) => ({
                key: i,
                cx: c.x.toFixed(1),
                cy: c.y.toFixed(1),
                css: c.point.score > THRESHOLD ? 'dot high' : 'dot',
                title: `${timeFormat.format(c.point.at)}: ${Math.round(c.point.score)}`
            })),
            last: coords[coords.length - 1]
        };
    }

    get linePath() { return this.chart.line; }
    get areaPath() { return this.chart.area; }
    get dots() { return this.chart.dots; }
    get lastX() { return this.chart.last.x.toFixed(1); }
    get lastY() { return this.chart.last.y.toFixed(1); }

    // Background bands and the threshold line.
    get chartLeft() { return LEFT; }
    get chartWidth() { return WIDTH - LEFT - RIGHT; }
    get chartRight() { return WIDTH - RIGHT; }
    get highTop() { return y(100); }
    get highHeight() { return y(THRESHOLD) - y(100); }
    get watchTop() { return y(THRESHOLD); }
    get watchHeight() { return y(WATCH) - y(THRESHOLD); }
    get lowTop() { return y(WATCH); }
    get lowHeight() { return y(0) - y(WATCH); }
    get thresholdY() { return y(THRESHOLD); }
    get thresholdLabelY() { return y(THRESHOLD) - 5; }
    get axis() {
        return [0, 40, 70, 100].map((value) => ({ value, y: y(value) + 4 }));
    }
    get startLabel() { return timeFormat.format(this.points[0].at); }
    get endLabel() { return timeFormat.format(this.points[this.points.length - 1].at); }
    get labelY() { return HEIGHT - 6; }
    get viewBox() { return `0 0 ${WIDTH} ${HEIGHT}`; }
}
