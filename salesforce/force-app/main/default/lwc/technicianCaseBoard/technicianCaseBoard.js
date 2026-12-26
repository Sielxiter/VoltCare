import { LightningElement, wire } from 'lwc';
import { refreshApex } from '@salesforce/apex';
import getMyCases from '@salesforce/apex/TechnicianCaseController.getMyCases';
import getCaseStatusOptions from '@salesforce/apex/TechnicianCaseController.getCaseStatusOptions';
import updateMyCaseStatus from '@salesforce/apex/TechnicianCaseController.updateMyCaseStatus';

const PRIORITY_FILTERS = [
    { label: 'All priorities', value: 'all' },
    { label: 'High', value: 'High' },
    { label: 'Medium', value: 'Medium' },
    { label: 'Low', value: 'Low' }
];

export default class TechnicianCaseBoard extends LightningElement {
    cases = [];
    statusOptions = [];
    activeView = 'overview';
    statusFilter = 'all';
    priorityFilter = 'all';
    searchTerm = '';
    errorMessage;
    feedbackMessage;
    feedbackIsError = false;
    isLoading = true;
    wiredCasesResult;

    @wire(getMyCases)
    wiredCases(result) {
        this.wiredCasesResult = result;
        const { data, error } = result;
        if (data) {
            this.cases = data.map((item) => this.decorateCase(item));
            this.errorMessage = undefined;
        } else if (error) {
            this.cases = [];
            this.errorMessage = this.reduceError(error);
        }
        this.isLoading = false;
    }

    @wire(getCaseStatusOptions)
    wiredStatusOptions({ data, error }) {
        if (data) {
            this.statusOptions = data.map((status) => ({ label: status, value: status }));
        } else if (error) {
            this.errorMessage = this.reduceError(error);
        }
    }

    decorateCase(item) {
        const priority = (item.priority || '').toLowerCase();
        const priorityClass = priority === 'high' ? 'priority-high' : priority === 'medium' ? 'priority-medium' : 'priority-low';
        return { ...item, draftStatus: item.status, saveDisabled: true, priorityClass: `priority-tag ${priorityClass}` };
    }

    get totalCount() { return this.cases.length; }
    get openCount() { return this.cases.filter((item) => !item.isClosed).length; }
    get closedCount() { return this.cases.filter((item) => item.isClosed).length; }
    get highPriorityCount() { return this.cases.filter((item) => !item.isClosed && item.priority === 'High').length; }
    get hasCases() { return this.totalCount > 0; }
    get hasOpenCases() { return this.openCount > 0; }
    get recentCases() { return this.cases.filter((item) => !item.isClosed).slice(0, 4); }
    get hasRecentCases() { return this.recentCases.length > 0; }
    get showOverview() { return this.activeView === 'overview'; }
    get showCases() { return this.activeView === 'cases'; }
    get showInsights() { return this.activeView === 'insights'; }
    get overviewNavClass() { return this.navClass('overview'); }
    get casesNavClass() { return this.navClass('cases'); }
    get insightsNavClass() { return this.navClass('insights'); }
    get overviewCurrent() { return this.showOverview ? 'page' : null; }
    get casesCurrent() { return this.showCases ? 'page' : null; }
    get insightsCurrent() { return this.showInsights ? 'page' : null; }
    get feedbackClass() { return this.feedbackIsError ? 'notice error' : 'notice success'; }
    get pageTitle() {
        return { overview: 'Good to see you.', cases: 'My maintenance cases', insights: 'Workload insights' }[this.activeView];
    }
    get pageDescription() {
        return { overview: 'Here is what needs your attention today.', cases: 'Review and update the cases assigned to you.', insights: 'A clear view of your assigned maintenance workload.' }[this.activeView];
    }
    get statusFilterOptions() { return [{ label: 'All statuses', value: 'all' }, ...this.statusOptions]; }
    get priorityFilterOptions() { return PRIORITY_FILTERS; }
    get filteredCases() {
        const search = this.searchTerm.trim().toLowerCase();
        return this.cases.filter((item) =>
            (this.statusFilter === 'all' || item.status === this.statusFilter) &&
            (this.priorityFilter === 'all' || item.priority === this.priorityFilter) &&
            (!search || [item.caseNumber, item.subject, item.chargingPoint]
                .some((value) => (value || '').toLowerCase().includes(search)))
        );
    }
    get filteredCount() { return this.filteredCases.length; }
    get hasFilteredCases() { return this.filteredCount > 0; }
    get statusBreakdown() { return this.breakdown(this.cases, 'status'); }
    get priorityBreakdown() { return this.breakdown(this.cases.filter((item) => !item.isClosed), 'priority'); }

    breakdown(items, key) {
        const counts = new Map();
        items.forEach((item) => {
            const name = item[key] || 'Unspecified';
            counts.set(name, (counts.get(name) || 0) + 1);
        });
        const largest = Math.max(1, ...counts.values());
        return [...counts.entries()]
            .sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))
            .map(([name, count]) => ({ name, count, widthStyle: `width: ${Math.round(count / largest * 100)}%` }));
    }

    navClass(view) { return this.activeView === view ? 'nav-item active' : 'nav-item'; }
    handleNavigation(event) { this.activeView = event.currentTarget.dataset.view; this.feedbackMessage = undefined; }
    handleSearch(event) { this.searchTerm = event.target.value; }
    handleStatusFilter(event) { this.statusFilter = event.detail.value; }
    handlePriorityFilter(event) { this.priorityFilter = event.detail.value; }
    handleStatusChange(event) {
        const caseId = event.currentTarget.dataset.id;
        this.cases = this.cases.map((item) => item.id === caseId
            ? { ...item, draftStatus: event.detail.value, saveDisabled: event.detail.value === item.status }
            : item);
    }

    async handleSave(event) {
        const caseId = event.currentTarget.dataset.id;
        const caseItem = this.cases.find((item) => item.id === caseId);
        if (!caseItem || caseItem.saveDisabled) return;
        this.cases = this.cases.map((item) => item.id === caseId ? { ...item, saveDisabled: true } : item);
        try {
            await updateMyCaseStatus({ caseId, newStatus: caseItem.draftStatus });
            await refreshApex(this.wiredCasesResult);
            this.feedbackIsError = false;
            this.feedbackMessage = `Case #${caseItem.caseNumber} updated to ${caseItem.draftStatus}.`;
        } catch (error) {
            this.cases = this.cases.map((item) => item.id === caseId ? { ...item, saveDisabled: false } : item);
            this.feedbackIsError = true;
            this.feedbackMessage = this.reduceError(error);
        }
    }

    async handleRefresh() {
        if (!this.wiredCasesResult) return;
        this.isLoading = true;
        try {
            await refreshApex(this.wiredCasesResult);
            this.feedbackMessage = undefined;
        } catch (error) {
            this.feedbackIsError = true;
            this.feedbackMessage = this.reduceError(error);
        } finally {
            this.isLoading = false;
        }
    }

    reduceError(error) {
        if (Array.isArray(error?.body)) return error.body.map((item) => item.message).join(', ');
        return error?.body?.message || error?.message || 'An unexpected error occurred.';
    }
}
