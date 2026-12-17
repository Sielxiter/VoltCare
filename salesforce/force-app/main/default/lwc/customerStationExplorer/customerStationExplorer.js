import { LightningElement } from 'lwc';
import getStations from '@salesforce/apex/CustomerStationController.getStations';
import startSession from '@salesforce/apex/CustomerSessionController.startSession';
import getActiveSession from '@salesforce/apex/CustomerSessionController.getActiveSession';
import getMySessions from '@salesforce/apex/CustomerSessionController.getMySessions';
import getMyCases from '@salesforce/apex/CustomerCaseController.getMyCases';

const VIEWS = [
    { id: 'overview', label: 'Overview', title: 'Overview', icon: 'utility:home' },
    { id: 'stations', label: 'Stations', title: 'Charging stations', icon: 'utility:location' },
    { id: 'sessions', label: 'My charging', title: 'My charging', icon: 'utility:clock' },
    { id: 'cases', label: 'Support', title: 'Support', icon: 'utility:case' }
];
const STATUS = {
    Disponible: { label: 'Available', css: 'free' },
    'En charge': { label: 'In use', css: 'busy' },
    'Hors service': { label: 'Out of service', css: 'down' }
};

export default class CustomerStationExplorer extends LightningElement {
    activeView = 'overview';
    stations = [];
    sessions = [];
    cases = [];
    activeSession;
    selectedStationId;
    search = '';
    loaded = false;
    starting = false;
    error;
    actionError;

    connectedCallback() { this.load(); }

    async load() {
        this.error = undefined;
        try {
            const [stations, active, sessions, cases] = await Promise.all([
                getStations(), getActiveSession(), getMySessions(), getMyCases()
            ]);
            this.stations = stations;
            this.activeSession = active;
            this.sessions = sessions;
            this.cases = cases;
            if (!stations.some((station) => station.id === this.selectedStationId)) {
                this.selectedStationId = stations[0]?.id;
            }
            this.loaded = true;
        } catch (error) {
            this.error = error?.body?.message || 'Your data could not be loaded. Please try again.';
        }
    }

    navigate(event) {
        const { view, id } = event.currentTarget.dataset;
        if (id) this.selectedStationId = id;
        this.activeView = view;
        this.actionError = undefined;
        this.load();
    }
    handleSearch(event) { this.search = event.target.value.trim().toLowerCase(); }
    selectStation(event) { this.selectedStationId = event.currentTarget.dataset.id; }

    async startCharging(event) {
        this.starting = true;
        this.actionError = undefined;
        try {
            await startSession({ borneId: event.currentTarget.dataset.id });
            this.activeView = 'sessions';
        } catch (error) {
            this.actionError = error?.body?.message || 'The charging session could not be started.';
        } finally {
            this.starting = false;
            this.load();
        }
    }

    get navItems() {
        return VIEWS.map((view) => {
            const current = view.id === this.activeView;
            return { ...view, css: current ? 'nav-item active' : 'nav-item', current: current ? 'page' : null };
        });
    }
    get title() { return VIEWS.find((view) => view.id === this.activeView).title; }
    get loading() { return !this.loaded && !this.error; }
    get showOverview() { return this.loaded && this.activeView === 'overview'; }
    get showStations() { return this.loaded && this.activeView === 'stations'; }
    get showSessions() { return this.activeView === 'sessions'; }
    get showCases() { return this.activeView === 'cases'; }

    get availableCount() { return this.stations.reduce((total, station) => total + station.availablePoints, 0); }
    get pointCount() { return this.stations.reduce((total, station) => total + station.totalPoints, 0); }
    get openCases() { return this.cases.filter((item) => item.Status !== 'Closed').slice(0, 3); }
    get noOpenCases() { return this.openCases.length === 0; }
    get recentSessions() {
        return this.sessions.filter((item) => item.status !== 'En cours').slice(0, 4).map((item) => ({
            ...item, energyLabel: item.energy == null ? '' : `${item.energy} kWh`
        }));
    }
    get noRecentSessions() { return this.recentSessions.length === 0; }

    get stationCards() {
        return this.stations.map((station) => ({
            ...station,
            css: station.id === this.selectedStationId ? 'station selected' : 'station',
            pressed: station.id === this.selectedStationId ? 'true' : 'false',
            chargingPoints: station.chargingPoints.map((point) => this.decorate(point))
        }));
    }
    get visibleStations() {
        return this.stationCards.filter((station) =>
            `${station.name} ${station.city} ${station.address}`.toLowerCase().includes(this.search));
    }
    get noMatch() { return this.visibleStations.length === 0; }
    get selectedStation() { return this.stationCards.find((station) => station.id === this.selectedStationId); }

    decorate(point) {
        const status = STATUS[point.status] || { label: point.status || 'Unknown', css: 'down' };
        return {
            ...point,
            shortName: point.name.split(' ').pop(),
            statusLabel: status.label,
            description: `${point.name}: ${status.label}`,
            bayCss: `bay ${status.css}`,
            tagCss: `tag ${status.css}`,
            canStart: point.status === 'Disponible' && !this.activeSession
        };
    }
}
