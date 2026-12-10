Include Ensemble

/// Business operation that maintains the patient referential (table data.patient) from the identities extracted from the
/// interoperability messages (training.referential.ADTToPatient). The referential is independent of the messages: it can be
/// queried (SQL, analytics) without reading them, and survives their purge.
/// Upsert: the patient is found by its IPP; created if unknown, else updated. A value absent from the message never erases
/// the one already stored (an ADT^A08 may carry only a part of the identity).
Class training.referential.PatientOperation Extends Ens.BusinessOperation
{

Parameter INVOCATION = "Queue";

/// Properties copied as they are when the message gives a value (the address and the status have their own rules)
Parameter COPIED = "INS,SSN,lastName,birthName,firstName,sex,DOB,DOD,email,mobilePhone,phone,otherPhone,nationality,maritalStatus";

Method Upsert(pRequest As training.referential.msg.PatientRequest, Output pResponse As Ens.Response) As %Status
{
	Set tSC = $$$OK
	Try {
		If pRequest.IPP = "" {
			Set tSC = $$$ERROR($$$GeneralError, "No IPP (PID-3, identifier type PI) in message " _ pRequest.messageControlId _ ": patient not stored in the referential")
			Quit
		}

		Set tId = ..FindByIPP(pRequest.IPP)
		Set tNew = (tId = "")
		Set tPatient = $Select(tNew: ##class(data.patient).%New(), 1: ##class(data.patient).%OpenId(tId))
		If '$IsObject(tPatient) {
			Set tSC = $$$ERROR($$$GeneralError, "Cannot open data.patient " _ tId)
			Quit
		}

		Set tPatient.IPP = pRequest.IPP
		// value by value: an empty value of the message keeps the one in the referential
		Set tList = ..#COPIED
		For i = 1:1:$Length(tList, ",") {
			Set tProp = $Piece(tList, ",", i)
			Set tValue = $Property(pRequest, tProp)
			Set:(tValue '= "") $Property(tPatient, tProp) = tValue
		}
		// link to the reference table of the countries (the message gives a code or a name)
		If pRequest.nationality '= "" {
			Set tCountry = ##class(ref.country).Resolve(pRequest.nationality)
			Set:(tCountry '= "") tPatient.nationalityCountry = ##class(ref.country).%OpenId(tCountry)
		}
		// the address is replaced as a whole, and only when it is complete (postal code and city are required by data.address)
		If (pRequest.postalCode '= "") && (pRequest.city '= "") {
			Set tPatient.homeAddress = ##class(data.address).%New()
			Set tPatient.homeAddress.Street = pRequest.street
			Set tPatient.homeAddress.PostalCode = pRequest.postalCode
			Set tPatient.homeAddress.City = pRequest.city
			Set tPatient.homeAddress.Country = pRequest.country
		}
		// status: given by the message (deleted, qualified, unqualified); a new patient without any indication is unqualified
		If pRequest.status '= "" {
			Set tPatient.status = pRequest.status
		} ElseIf tNew {
			Set tPatient.status = "unqualified"
		}
		Set tPatient.updatedAt = $ZDateTime($Horolog, 3)

		Set tSC = tPatient.%Save()
		Quit:$$$ISERR(tSC)
		$$$LOGINFO($Select(tNew: "Patient created", 1: "Patient updated") _ " in the referential: IPP " _ pRequest.IPP _ ", data.patient " _ tPatient.%Id() _ " (event " _ pRequest.eventType _ ", message " _ pRequest.messageControlId _ ")")
	} Catch ex {
		Set tSC = ex.AsStatus()
	}
	Quit tSC
}

/// Id of the data.patient with this IPP, "" if there is none (several: the most recent one, which is the one that was updated last)
ClassMethod FindByIPP(pIPP As %String) As %String
{
	Set tId = ""
	&sql(SELECT MAX(ID) INTO :tId FROM data.patient WHERE IPP = :pIPP)
	Return $Select(SQLCODE < 0: "", 1: $Get(tId))
}

XData MessageMap
{
<MapItems>
  <MapItem MessageType="training.referential.msg.PatientRequest">
    <Method>Upsert</Method>
  </MapItem>
</MapItems>
}

}
