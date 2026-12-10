# Patient referential (TRAINING namespace)

Every ADT message received by the **Patient Information from IHE PAM** services and every ORU message received by the **LAB RESULT from DGLAB** services (MLLP, HTTP, FILE) is also transformed into a
patient identity and stored in the table `data.patient`: the data is then held in a patient referential, independent of the
interoperability messages (it survives their purge and can be queried for analytics). **Only the TRAINING namespace** is concerned.

```
Patient Information from IHE PAM - * (ADT) / LAB RESULT from DGLAB - * (ORU)  ──►  HL7 (existing routing, unchanged)
                                      └─►  Patient Referential Router ──(training.referential.ADTToPatient)──►  Patient Referential ──►  data.patient
```

| Element | Role |
|---|---|
| [training.referential.Rules](../iris/src/training/referential/Rules.cls) | rule of the router: every ADT goes through the transformation |
| [training.referential.ADTToPatient](../iris/src/training/referential/ADTToPatient.cls) / [ORUToPatient](../iris/src/training/referential/ORUToPatient.cls) | HL7 ADT / ORU → `training.referential.msg.PatientRequest` (the PID of an ORU is nested in groups: `Util.Pid` finds it wherever it is) |
| [training.referential.Util](../iris/src/training/referential/Util.cls) | extraction rules (below) |
| [training.referential.PatientOperation](../iris/src/training/referential/PatientOperation.cls) | upsert in `data.patient` |
| [training.referential.Setup](../iris/src/training/referential/Setup.cls) | adds the 2 items to the productions of the namespace and the router to the services; idempotent |

The existing routing rule (`DGLAB.router.HL7`, shared with the DGLAB namespace) is not modified.

## Extraction rules

| `data.patient` | HL7 |
|---|---|
| IPP (business key) | PID-3, identifier type `PI` (else the first identifier that is not an INS) |
| INS | PID-3, type `INS-NIR` (or OID 1.2.250.1.213.1.4.8) |
| lastName / firstName | PID-5, name type `L` (else the first that is not `D`) |
| birthName | PID-5, name type `D` |
| sex | PID-8: M→1, F→2, any other value→3 |
| DOB / DOD | PID-7 / PID-29 |
| email, mobilePhone, phone | PID-13 (Internet or XTN.4 / equipment `CP` / others); otherPhone = PID-14 |
| homeAddress | PID-11 (type `H`, else the first), stored only if the postal code (5 digits) **and** the city are given |
| maritalStatus | PID-16 (W→V; a value unknown to the table is ignored) |
| status | A23 → `deleted`; else PID-32 (`VALI` → `qualified`, other → `unqualified`); a new patient without indication is `unqualified` |

Upsert: the patient is found by IPP (index `IPPIdx`), created if unknown. **A value absent from the message never erases the
stored one** (an A08 may carry only a part of the identity). A message without IPP goes in error (visible in the Event Log).

Changes to the existing model: `data.address` no longer requires the postal code and the city (an ADT often has no address, and
`data.patient` could not be saved without), and `data.patient` has a non-unique index `IPPIdx` on the IPP.

## Deployment

```bash
./deploy-referential.sh --target aws     # aws-dev: copies the sources, compiles, installs (no login on the AWS console)
./deploy-referential.sh --target local   # local-dev: asks for an IRIS login (or IRIS_LOGIN_USER / IRIS_LOGIN_PASSWORD)
```

A new image build does it too ([iris.script](../iris/iris.script) and the definition of `TRAININGPKG.FoundationProduction`).
Check: `SELECT IPP, lastName, firstName, status, updatedAt FROM data.patient ORDER BY ID DESC` in TRAINING after an ADT.
