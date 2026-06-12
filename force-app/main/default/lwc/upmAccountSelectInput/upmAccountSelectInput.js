import { LightningElement, api, track } from 'lwc';
import searchAccounts from '@salesforce/apex/UpmAccountSelectorController.searchAccounts';
import getRecentSearchTerm from '@salesforce/apex/UpmAccountSelectorController.getRecentSearchTerm';

/**
 * upmAccountSelectInput — SELF-CONTAINED INPUT/editor LWC for the
 * UpmAccountSelectorInput Custom Lightning Type (target:
 * lightning__AgentforceInput, <targetType name="c__UpmAccountSelectorInput"/>).
 *
 * Design: the editor's `value` starts EMPTY so the planner renders it and waits
 * for the user (the proven user_input behavior — the action input is left
 * unbound in the .agent file). The widget does its OWN Account search via the
 * UpmAccountSelectorController, so there is nothing to pre-seed.
 *
 * Flow: user types a term -> Search -> imperative Apex -> checkboxes -> tick ->
 * on each change we write { selectedAccountIds, selectedAccountNames } into
 * `value` and dispatch `valuechange` (the contract the platform collects on
 * submit). `readOnly` is flipped true by the platform post-submit.
 */
export default class UpmAccountSelectInput extends LightningElement {
    _value;

    @api readOnly = false;

    @api
    get value() {
        return this._value;
    }
    set value(v) {
        this._value = v;
        const pre = (v && v.selectedAccountIds) || [];
        this._selectedIds = new Set(Array.isArray(pre) ? pre : []);
    }

    @track searchTerm = '';
    @track _options = []; // [{ id, name }] from the controller
    @track _selectedIds = new Set();
    @track loading = false;
    @track searched = false;

    /**
     * On mount, pull the search term the employee typed in chat (cached
     * server-side by CacheSearchTermAction) and auto-run the search so the
     * editor opens pre-filtered. The term arrives via this Apex side-channel,
     * NOT via the editor's `value` — so the action input stays unbound and the
     * planner still renders-and-waits. Empty/failed fetch = manual search box.
     */
    connectedCallback() {
        if (this.readOnly || this.searched) {
            return;
        }
        getRecentSearchTerm()
            .then((term) => {
                if (term && term.trim()) {
                    this.searchTerm = term.trim();
                    this.handleSearch();
                }
            })
            .catch((error) => {
                // eslint-disable-next-line no-console
                console.error('upmAccountSelectInput: getRecentSearchTerm failed', error);
            });
    }

    get accounts() {
        return this._options.map((o) => ({
            id: o.id,
            name: o.name,
            checked: this._selectedIds.has(o.id)
        }));
    }

    get hasAccounts() {
        return this._options.length > 0;
    }

    get selectedCount() {
        return this._selectedIds.size;
    }

    get noResults() {
        return this.searched && !this.loading && this._options.length === 0;
    }

    handleTermChange(event) {
        this.searchTerm = event.target.value;
    }

    handleSearch() {
        const term = (this.searchTerm || '').trim();
        if (!term) {
            return;
        }
        this.loading = true;
        searchAccounts({ searchString: term })
            .then((result) => {
                this._options = Array.isArray(result) ? result : [];
                this.searched = true;
            })
            .catch((error) => {
                // eslint-disable-next-line no-console
                console.error('upmAccountSelectInput: searchAccounts failed', error);
                this._options = [];
                this.searched = true;
            })
            .finally(() => {
                this.loading = false;
            });
    }

    handleCheckboxChange(event) {
        const id = event.target.dataset.id;
        if (!id) {
            return;
        }
        if (event.target.checked) {
            this._selectedIds.add(id);
        } else {
            this._selectedIds.delete(id);
        }
        this._selectedIds = new Set(this._selectedIds);
        this._writeBack();
    }

    /**
     * Push the current selection into `value` and notify the platform. The
     * platform listens for `valuechange` to collect the edited value on submit.
     */
    _writeBack() {
        const selectedIds = [];
        const selectedNames = [];
        for (const o of this._options) {
            if (this._selectedIds.has(o.id)) {
                selectedIds.push(o.id);
                selectedNames.push(o.name);
            }
        }
        const updated = Object.assign({}, this._value, {
            selectedAccountIds: selectedIds,
            selectedAccountNames: selectedNames
        });
        this._value = updated;

        this.dispatchEvent(
            new CustomEvent('valuechange', {
                detail: { value: updated },
                bubbles: true,
                composed: true
            })
        );
    }
}
