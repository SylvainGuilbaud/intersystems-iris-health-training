#!/usr/bin/env python3
"""Génère les pivots et le tableau de bord IRIS BI (format DFI) du référentiel patient :
iris/src/training/analytics/dashboards/*.xml, sur le cube PatientReferentiel (training.analytics.PatientCube).

Ils s'affichent dans DSW (/dsw) et dans le portail IRIS (Analytics) ; le cube est tenu à jour en temps réel par les triggers de data.patient.
Usage : python3 scripts/gen_patient_dashboards.py       puis       ./deploy-analytics.sh
"""
from html import escape
from pathlib import Path

OUT = Path(__file__).resolve().parent.parent / "iris" / "src" / "training" / "analytics" / "dashboards"
PIVOT_DIR, DASH_DIR = "Patients/Pivots", "Patients"
CUBE = "PATIENTREFERENTIEL"
TIME = "2026-12-10T12:00:00.000Z"

STATUT = "[Statut].[H1].[Statut]"
SEXE = "[Sexe].[H1].[Sexe]"
AGE = "[TrancheAge].[H1].[TrancheAge]"
NATIONALITE = "[Nationalite].[H1].[Nationalite]"
DEPARTEMENT = "[Geographie].[H1].[Departement]"
VILLE = "[Geographie].[H1].[Ville]"
CREATION = "[Creation].[H1].[Jour]"
MAJ = "[MiseAJour].[H1].[Jour]"
HEURE = "[HeureMaj].[H1].[Heure]"
JOUR_ACT = "[Jour].[H1].[Jour]"       # cube PatientActivite
TYPE_ACT = "[Type].[H1].[Type]"


def _level(tag, spec, text="", head=None, order=None, key="", value="", direction="BDESC"):
    head_attrs = f'headEnabled="true" headCount="{head}"' if head else 'headEnabled="false" headCount=""'
    order_attrs = (f'orderEnabled="true" orderExpression="{escape(order)}" orderDirection="{direction}"'
                   if order else f'orderEnabled="false" orderExpression="" orderDirection="{direction}"')
    return (f'<{tag} spec="{escape(spec, quote=True)}" key="{escape(key, quote=True)}" value="{escape(value, quote=True)}" text="{escape(text, quote=True)}" '
            f'{head_attrs} filterEnabled="false" filterExpression="" {order_attrs} aggEnabled="false" aggFunction="" '
            f'aggFunctionParm="" levelCaption="" levelFormat="" levelSummary="" levelType="" drillLevel="0" advanced="false" '
            f'levelStyle="" levelHeaderStyle="" suppress8020="false" drilldownSpec="" enabled="true"></{tag}>')


def pivot(name, title, rows, measures, filters=(), totals=False, columns=(), cube=CUBE):
    """rows : [dict(spec, head, order)] ; measures : noms de mesures ; filters : [(niveau, "&[clé]", texte)]."""
    parts = [
        '<?xml version="1.0" encoding="UTF-8"?>', '<Export generator="Cache">',
        f'<Document name="{PIVOT_DIR.replace("/", "-")}-{name}.pivot.DFI">',
        f'<pivot xmlns="http://www.intersystems.com/deepsee/library" name="{escape(name)}" folderName="{PIVOT_DIR}" title="{escape(title, quote=True)}" '
        f'description="" keywords="" owner="" shared="true" public="false" locked="false" resource="" timeCreated="{TIME}" '
        f'createdBy="_SYSTEM" category="" bookCover="" mdx="" cellWidth="120" columnHeaderStyle="" rowHeaderStyle="" cellStyle="" '
        f'rowLabelSpan="true" columnLabelSpan="true" cellHeight="22" showEmptyRows="false" showEmptyColumns="false" cubeName="{cube}" '
        f'caption="" listing="" listingRows="" showStatus="true" canDrillDown="true" pageSize="100" colorScale="" rowTotals="{str(totals).lower()}" '
        f'columnTotals="false" rowTotalAgg="sum" columnTotalAgg="sum" rowTotalSource="page" showZebra="false" showRowCaption="true" '
        f'printTitle="" printSubtitle="" printSubtitleOn="" showUser="" printPageSize="" printOrientation="1" printMarginTop="" '
        f'printMarginLeft="" printMarginRight="" printMarginBottom="" printLabelWidth="" printCellWidth="" autoExecute="true" '
        f'previewMode="false" manualMode="false" userMDX="" chartMarginTop="" chartMarginLeft="" chartMarginRight="" chartMarginBottom="" '
        f'maxRows="" showFilters="" showListingFilters="" showDate="" nowDisplayFormat="" measureLocation="columns" hideMeasures="1" '
        f'backgroundImage="" backgroundOpacity=".12">',
        '<rowAxisOptions spec="" key="" value="" text="" headEnabled="false" headCount="" filterEnabled="false" filterExpression="" '
        'orderEnabled="false" orderExpression="" orderDirection="BDESC" aggEnabled="false" aggFunction="" aggFunctionParm="" levelCaption="" '
        'levelFormat="" levelSummary="" levelType="" drillLevel="0" advanced="false" levelStyle="" levelHeaderStyle="" suppress8020="false" '
        'drilldownSpec="" enabled="true"></rowAxisOptions>',
        '<columnAxisOptions spec="" key="" value="" text="" headEnabled="false" headCount="" filterEnabled="false" filterExpression="" '
        'orderEnabled="false" orderExpression="" orderDirection="BDESC" aggEnabled="false" aggFunction="" aggFunctionParm="" levelCaption="" '
        'levelFormat="" levelSummary="" levelType="" drillLevel="0" advanced="false" levelStyle="" levelHeaderStyle="" suppress8020="false" '
        'drilldownSpec="" enabled="true"></columnAxisOptions>',
    ]
    for r in rows:
        parts.append(_level("rowLevel", r["spec"], r.get("text", ""), r.get("head"), r.get("order"), direction=r.get("direction", "BDESC")))
    for c in columns:
        parts.append(_level("columnLevel", c["spec"], c.get("text", "")))
    for m in measures:
        parts.append(_level("measure", f"[Measures].[{m}]", m))
    for level, key, text in filters:
        parts.append(_level("filter", f"{level}.{key}", text, key=key, value=text))
    parts += ["<sqlRestriction></sqlRestriction>", "</pivot>", "</Document></Export>"]
    return "\n".join(parts) + "\n"


KINDS = {  # kind -> (type, subtype, subtypeClass)
    "pivot": ("pivot", "pivot", ""),
    "line": ("pivot", "lineChartMarkers", "lineChart"),
    "column": ("pivot", "columnChart", "barChart"),
    "bar": ("pivot", "barChart", "barChart"),
    "pie": ("pivot", "pieChart", "pieChart"),
}


def widget(name, title, pivot_name, kind, row, col, rows, cols, filters=()):
    wtype, subtype, subclass = KINDS[kind]
    head = (f'<widget name="{escape(name)}" type="{wtype}" subtype="{subtype}" subtypeClass="{subclass}" '
            f'title="{escape(title, quote=True)}" dataSource="{PIVOT_DIR}/{pivot_name}.pivot" dataLink="" drillDownDataSource="" '
            f'width="200" height="200" sidebarContent="" showSidebar="false" sidebarWidth="" maximized="false" homeRowL="{row}" '
            f'homeColL="{col}" colSpanL="{cols}" rowSpanL="{rows}" showToolbar="true" showToolbarBottomBorder="true" '
            f'showToolbarOnlyWhenMaximized="false" colorToolbar="#F0F0F0" opacityToolbar="1" backgroundColor="#F0F0F0" opacity="1" '
            f'theme="" dataColorList="">')
    controls = "".join(
        f'<control name="" action="applyFilter" target="*" targetProperty="{escape(target, quote=True)}" location="dashboard" '
        f'type="auto" controlClass="" label="{escape(label, quote=True)}" title="" value="" text="" readOnly="false" valueList="" '
        f'displayList="" activeWhen=""><valueRequired>false</valueRequired></control>' for target, label in filters)
    return head + controls + "</widget>"


def dashboard(name, title, description, widgets):
    attrs = (f'xmlns="http://www.intersystems.com/deepsee/library" name="{escape(name)}" folderName="{DASH_DIR}" title="{escape(title, quote=True)}" '
             f'description="{escape(description, quote=True)}" keywords="" owner="" shared="true" public="true" locked="false" resource="" '
             f'timeCreated="{TIME}" createdBy="_SYSTEM" category="" bookCover="" scheme="" worklistCount="2" snapTo="true" snapGrid="true" '
             f'gridRows="16" gridCols="12" canResize="true" canModify="true" showTitleBar="true" titleBarOpacity="" titleBarColor="" '
             f'selectedTitleBarOpacity="" selectedTitleBarColor="" titleBarTextColor="" selectedTitleBarTextColor="" titleBarFont="" '
             f'companyName="" companyLogo="" companyStyle="" backgroundColor="white" backgroundImage="none" backgroundRepeat="no-repeat" '
             f'backgroundSize="100% 100%" backgroundOpacity="1" widgetBorders="1px solid #F0F0F0" widgetBordersSwitch="edit" '
             f'widgetBordersColor="#F0F0F0" widgetBordersStyle="solid" widgetBordersWidth="1" widgetBordersToggle="true"')
    body = "\n  ".join(widgets)
    return (f'<?xml version="1.0" encoding="UTF-8"?>\n<Export generator="Cache">\n<Document name="{DASH_DIR}-{name}.dashboard.DFI">\n'
            f'<dashboard {attrs}>\n  {body}\n</dashboard>\n</Document></Export>\n')


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    for old in OUT.glob("*.xml"):
        old.unlink()
    PATIENTS = ["Patients"]
    top = lambda level, n: [dict(spec=f"{level}.Members", head=n, order="[Measures].[Patients]")]
    pivots = {
        "Synthese": pivot("Synthese", "Synthèse par statut d'identité", [dict(spec=f"{STATUT}.Members")],
                          ["Patients", "Temporaires", "Decedes", "Age"], totals=True),
        "Statut": pivot("Statut", "Patients par statut d'identité", [dict(spec=f"{STATUT}.Members")], PATIENTS),
        "Sexe": pivot("Sexe", "Patients par sexe", [dict(spec=f"{SEXE}.Members")], PATIENTS),
        "TrancheAge": pivot("TrancheAge", "Patients par tranche d'âge", [dict(spec=f"{AGE}.Members")], PATIENTS),
        "Nationalite": pivot("Nationalite", "Nationalités les plus fréquentes", top(NATIONALITE, 10), PATIENTS),
        "Departement": pivot("Departement", "Départements de domicile les plus fréquents", top(DEPARTEMENT, 10), PATIENTS),
        # Temps réel : fenêtre glissante (« NOW » relatif) ; cube PatientActivite (journal des créations / mises à jour / suppressions),
        # où les deux séries partagent le même axe des jours
        "ActiviteParJour": pivot("ActiviteParJour", "Activité du référentiel par jour (30 derniers jours)",
                                 [dict(spec=f"{JOUR_ACT}.&[NOW-30]:&[NOW]")], ["Evenements"],
                                 columns=[dict(spec=f"{TYPE_ACT}.Members")], cube="PATIENTACTIVITE"),
        "MajAujourdhui": pivot("MajAujourdhui", "Patients mis à jour aujourd'hui, par heure",
                               [dict(spec=f"{HEURE}.Members")], PATIENTS, filters=[(MAJ, "&[NOW]", "Aujourd'hui")]),
    }
    filters = [(STATUT, "Statut"), (SEXE, "Sexe"), (AGE, "Tranche d'âge"), (DEPARTEMENT, "Département"), (NATIONALITE, "Nationalité")]
    widgets = [
        widget("Synthese", "Synthèse par statut d'identité", "Synthese", "pivot", 0, 0, 3, 12, filters=filters),
        widget("Statut", "Statut d'identité", "Statut", "pie", 3, 0, 4, 4),
        widget("Sexe", "Sexe", "Sexe", "pie", 3, 4, 4, 4),
        widget("TrancheAge", "Tranche d'âge", "TrancheAge", "column", 3, 8, 4, 4),
        widget("Activite", "Créations et mises à jour par jour", "ActiviteParJour", "line", 7, 0, 4, 12),
        widget("Aujourdhui", "Mis à jour aujourd'hui, par heure", "MajAujourdhui", "column", 11, 0, 4, 4),
        widget("Departements", "Départements de domicile (top 10)", "Departement", "bar", 11, 4, 4, 4),
        widget("Nationalites", "Nationalités (top 10)", "Nationalite", "bar", 11, 8, 4, 4),
    ]
    for name, xml in pivots.items():
        (OUT / f"{DASH_DIR}-Pivots-{name}.pivot.xml").write_text(xml, encoding="utf-8")
    (OUT / f"{DASH_DIR}-Referentiel.dashboard.xml").write_text(
        dashboard("Referentiel", "Référentiel patient en temps réel",
                  "Patients du référentiel (data.patient) : mis à jour par les flux ADT / ORU, visibles ici sans délai (cube PatientReferentiel, sans DSTIME).",
                  widgets), encoding="utf-8")
    print(f"{len(pivots)} pivots + 1 tableau de bord dans {OUT}")


if __name__ == "__main__":
    main()
