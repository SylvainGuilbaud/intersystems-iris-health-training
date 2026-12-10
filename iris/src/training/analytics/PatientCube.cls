/// Analytics cube on the patient referential (<class>data.patient</class>), kept up to date in real time (no DSTIME): the triggers of
/// <class>data.patient</class> call <class>training.analytics.CubeSync</class> on every INSERT / UPDATE / DELETE, which
/// processes or deletes the fact of the patient. A patient created or modified by an ADT / ORU message (training.referential.PatientOperation)
/// is therefore visible in the pivots, the dashboards and DSW (/dsw) as soon as it is saved.
/// Build (once, and after a bulk load): <code>do ##class(%DeepSee.Utils).%BuildCube("PatientReferentiel",1,1)</code>
/// or <code>do ##class(training.analytics.Setup).Install()</code>.
Class training.analytics.PatientCube Extends %DeepSee.CubeDefinition [ DependsOn = data.patient, ProcedureBlock ]
{

/// Age in years at the date of death, or today (empty when the date of birth is unknown)
ClassMethod Age(pDOB As %Date, pDOD As %Date) As %Integer
{
	Quit:pDOB="" ""
	Quit (($Select(pDOD'="":pDOD,1:+$Horolog)-pDOB)\365.25)
}

/// Age bracket (labels sort in the natural order)
ClassMethod AgeGroup(pDOB As %Date, pDOD As %Date) As %String
{
	Set tAge=..Age(pDOB,pDOD)
	Quit:tAge="" "Non renseigné"
	Quit $Select(tAge<18:"0-17 ans",tAge<40:"18-39 ans",tAge<65:"40-64 ans",tAge<80:"65-79 ans",1:"80 ans et plus")
}

/// Label of the sex (1 = M, 2 = F, 3 = I: see data.patient)
ClassMethod Sex(pSex As %Integer) As %String
{
	Quit $Case(pSex,1:"Homme",2:"Femme",3:"Indéterminé",:"Non renseigné")
}

/// French département (two first digits of the postal code; 20xxx = Corse, 97/98 = overseas)
ClassMethod Department(pPostalCode As %String) As %String
{
	Quit:pPostalCode="" "Non renseigné"
	Quit $Extract(pPostalCode,1,$Select($Extract(pPostalCode,1,2)>96:3,1:2))
}

XData Cube [ XMLNamespace = "http://www.intersystems.com/deepsee" ]
{
<cube xmlns="http://www.intersystems.com/deepsee"
  name="PatientReferentiel"
  displayName="Référentiel patient"
  description="Un fait par patient du référentiel (data.patient), mis à jour en temps réel par les flux ADT / ORU."
  owner="_SYSTEM"
  sourceClass="data.patient"
  nullReplacement="Non renseigné"
  countMeasureName="Patients"
  countMeasureCaption="Nombre de patients"
  defaultListing="Détail">

  <measure name="Age" displayName="Âge moyen (ans)" sourceExpression="##class(training.analytics.PatientCube).Age(%source.DOB,%source.DOD)" aggregate="AVG" type="number" scale="1"/>
  <measure name="Temporaires" displayName="Identités temporaires" sourceProperty="isTemporary" aggregate="SUM" type="integer"/>
  <measure name="Decedes" displayName="Patients décédés" sourceExpression="$Select(%source.DOD'=&quot;&quot;:1,1:0)" aggregate="SUM" type="integer"/>

  <!-- Qualité de l'identité -->
  <dimension name="Statut" displayName="Statut de l'identité" hasAll="true" allCaption="Tous les statuts">
    <hierarchy name="H1">
      <level name="Statut" displayName="Statut" sourceProperty="status"/>
    </hierarchy>
  </dimension>

  <!-- Démographie -->
  <dimension name="Sexe" displayName="Sexe" hasAll="true" allCaption="Tous les sexes">
    <hierarchy name="H1">
      <level name="Sexe" displayName="Sexe" sourceExpression="##class(training.analytics.PatientCube).Sex(%source.sex)"/>
    </hierarchy>
  </dimension>
  <dimension name="TrancheAge" displayName="Tranche d'âge" hasAll="true" allCaption="Tous les âges">
    <hierarchy name="H1">
      <level name="TrancheAge" displayName="Tranche d'âge" sourceExpression="##class(training.analytics.PatientCube).AgeGroup(%source.DOB,%source.DOD)"/>
    </hierarchy>
  </dimension>
  <dimension name="Nationalite" displayName="Nationalité" hasAll="true" allCaption="Toutes les nationalités">
    <hierarchy name="H1">
      <level name="Nationalite" displayName="Nationalité" sourceProperty="nationalityCountry.nationality"/>
    </hierarchy>
  </dimension>

  <!-- Géographie de l'adresse du domicile -->
  <dimension name="Geographie" displayName="Domicile" hasAll="true" allCaption="Tous les domiciles">
    <hierarchy name="H1">
      <level name="Departement" displayName="Département" sourceExpression="##class(training.analytics.PatientCube).Department(%source.homeAddress.PostalCode)"/>
      <level name="Ville" displayName="Ville" sourceProperty="homeAddress.City"/>
    </hierarchy>
  </dimension>

  <!-- Temps : création et dernière mise à jour du patient (année > mois > jour) -->
  <dimension name="Creation" displayName="Création" sourceProperty="createdAt" type="time" calendar="gregorian" hasAll="true" allCaption="Toutes les dates">
    <hierarchy name="H1">
      <level name="Annee" displayName="Année" timeFunction="Year"/>
      <level name="Mois" displayName="Mois" timeFunction="MonthYear"/>
      <level name="Jour" displayName="Jour" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <dimension name="MiseAJour" displayName="Dernière mise à jour" sourceProperty="updatedAt" type="time" calendar="gregorian" hasAll="true" allCaption="Toutes les dates">
    <hierarchy name="H1">
      <level name="Annee" displayName="Année" timeFunction="Year"/>
      <level name="Mois" displayName="Mois" timeFunction="MonthYear"/>
      <level name="Jour" displayName="Jour" timeFunction="DayMonthYear"/>
    </hierarchy>
  </dimension>
  <dimension name="HeureMaj" displayName="Heure de mise à jour" sourceProperty="updatedAt" type="time" calendar="gregorian" hasAll="true" allCaption="Toutes les heures">
    <hierarchy name="H1">
      <level name="Heure" displayName="Heure" timeFunction="HourNumber"/>
    </hierarchy>
  </dimension>

  <!-- Les patients modifiés en dernier, en tête -->
  <listing name="Détail" displayName="Détail des patients" disabled="false"
    fieldList="IPP,lastName AS Nom,firstName AS Prenom,status AS Statut,%EXTERNAL(DOB) AS Naissance,homeAddress_City AS Ville,createdAt AS Cree,updatedAt AS MisAJour"
    orderBy="updatedAt DESC"/>

</cube>
}

}
