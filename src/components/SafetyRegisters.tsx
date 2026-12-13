import { useCallback, useEffect, useState, type FormEvent } from "react";
import { supabase } from "../lib/supabase";

type Employee = { id: string; first_name: string; last_name: string; employee_number: string | null; probation_end_date?: string | null };
type Action = { id:string; action_title:string; responsible_person:string; due_date:string; status:string };
type Risk = { id:string; activity_or_area:string; review_date:string|null; status:string };
type Training = { id: string; topic: string; provider: string | null; trainer: string | null; training_date: string; expiry_date: string | null; competency_required: boolean; notes: string | null };
type Attendance = { session_id: string; employee_id: string; attended: boolean; competency_result: string | null; certificate_reference: string | null };
type PpeIssue = { id: string; employee_id: string; item_name: string; quantity: number; issued_date: string; replacement_due: string | null; condition_on_issue: string | null; acknowledgement: string | null };
type Inspection = { id: string; title: string; description: string | null; status: string; created_at: string; metadata: Record<string, unknown> | null };

const dateToday = () => {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
};
const inspectionItems = [
  { key: "housekeeping", label: "Housekeeping and work areas" },
  { key: "access_routes", label: "Access routes and emergency exits" },
  { key: "machinery", label: "Machinery and guarding" },
  { key: "electrical", label: "Electrical safety" },
  { key: "fire_equipment", label: "Fire equipment" },
  { key: "first_aid", label: "First-aid facilities" },
  { key: "ppe", label: "PPE and safe work procedures" },
  { key: "chemicals", label: "Chemicals and hazardous substances" },
  { key: "welfare", label: "Welfare and sanitation" },
] as const;
const initialTraining = { topic: "", provider: "", trainer: "", training_date: dateToday(), expiry_date: "", competency_required: false, notes: "" };
const initialPpe = { employee_id: "", item_name: "", quantity: "1", issued_date: dateToday(), replacement_due: "", condition_on_issue: "New", acknowledgement: "" };
const initialInspection = () => ({
  area: "", inspector: "", inspection_date: dateToday(),
  housekeeping: "Compliant", access_routes: "Compliant", machinery: "Compliant", electrical: "Compliant",
  fire_equipment: "Compliant", first_aid: "Compliant", ppe: "Compliant", chemicals: "Compliant", welfare: "Compliant",
  findings: "", action_title: "", responsible_person: "", due_date: dateToday(), priority: "Medium",
});

export default function SafetyRegisters({ companyId, employees, actions = [], risks = [] }: { companyId: string; employees: Employee[]; actions?: Action[]; risks?: Risk[] }) {
  const [training, setTraining] = useState<Training[]>([]);
  const [attendance, setAttendance] = useState<Attendance[]>([]);
  const [ppe, setPpe] = useState<PpeIssue[]>([]);
  const [inspections, setInspections] = useState<Inspection[]>([]);
  const [trainingForm, setTrainingForm] = useState(initialTraining);
  const [attendanceForm, setAttendanceForm] = useState({ session_id: "", employee_id: "", competency_result: "Competent", certificate_reference: "" });
  const [ppeForm, setPpeForm] = useState(initialPpe);
  const [inspectionForm, setInspectionForm] = useState(initialInspection());
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  const load = useCallback(async () => {
    if (!supabase || !companyId) return;
    const [t, a, p, i] = await Promise.all([
      supabase.from("safety_training_sessions").select("id,topic,provider,trainer,training_date,expiry_date,competency_required,notes").eq("company_id", companyId).order("training_date", { ascending: false }),
      supabase.from("safety_training_attendance").select("session_id,employee_id,attended,competency_result,certificate_reference").eq("company_id", companyId),
      supabase.from("safety_ppe_issues").select("id,employee_id,item_name,quantity,issued_date,replacement_due,condition_on_issue,acknowledgement").eq("company_id", companyId).order("issued_date", { ascending: false }),
      supabase.from("workplace_records").select("id,title,description,status,created_at,metadata").eq("company_id", companyId).eq("record_type", "Safety inspection").order("created_at", { ascending: false }).limit(100),
    ]);
    const issue = t.error || a.error || p.error || i.error;
    if (issue) setError(issue.message);
    setTraining((t.data || []) as Training[]);
    setAttendance((a.data || []) as Attendance[]);
    setPpe((p.data || []) as PpeIssue[]);
    setInspections((i.data || []) as Inspection[]);
  }, [companyId]);

  useEffect(() => { void load(); }, [load]);

  async function saveInspection(ev: FormEvent) {
    ev.preventDefault();
    if (!supabase) return;
    setBusy(true); setError(""); setNotice("");
    const checklist = Object.fromEntries(inspectionItems.map(({ key }) => [key, inspectionForm[key]]));
    const failed = inspectionItems.filter(({ key }) => inspectionForm[key] === "Action required");
    if (failed.length && (!inspectionForm.action_title.trim() || !inspectionForm.responsible_person.trim() || !inspectionForm.due_date)) {
      setError("Add a corrective action, responsible person and due date for inspection findings that need action.");
      setBusy(false); return;
    }
    const description = [inspectionForm.findings.trim(), ...failed.map(({ label }) => label + ": action required")].filter(Boolean).join("\n");
    const { data: saved, error: saveError } = await supabase.from("workplace_records").insert({
      company_id: companyId, record_type: "Safety inspection", title: "Workplace inspection — " + inspectionForm.area,
      description, status: failed.length ? "Open" : "Closed", severity: failed.length ? "High" : "Low",
      due_date: failed.length ? inspectionForm.due_date : null,
      metadata: { inspection_date: inspectionForm.inspection_date, area: inspectionForm.area, inspector: inspectionForm.inspector, checklist, findings: inspectionForm.findings },
    }).select("id").single();
    if (saveError) {
      setError(saveError.message);
    } else {
      let actionCreated = true;
      if (failed.length) {
        const action = await supabase.from("safety_corrective_actions").insert({
          company_id: companyId, workplace_record_id: saved.id, action_title: inspectionForm.action_title,
          action_detail: "Inspection findings: " + failed.map(({ label }) => label).join(", ") + (inspectionForm.findings ? " — " + inspectionForm.findings : ""),
          responsible_person: inspectionForm.responsible_person, due_date: inspectionForm.due_date, priority: inspectionForm.priority,
        });
        if (action.error) { setError("Inspection saved, but the corrective action could not be created: " + action.error.message); actionCreated = false; }
      }
      setNotice(failed.length ? (actionCreated ? "Inspection saved and corrective action created." : "Inspection saved. Add the corrective action manually in the corrective actions register.") : "Inspection completed and saved.");
      setInspectionForm(initialInspection());
      await load();
    }
    setBusy(false);
  }

  async function saveTraining(ev: FormEvent) {
    ev.preventDefault(); if (!supabase) return;
    setBusy(true); setError(""); setNotice("");
    const { error } = await supabase.from("safety_training_sessions").insert({
      ...trainingForm, company_id: companyId, provider: trainingForm.provider || null,
      trainer: trainingForm.trainer || null, expiry_date: trainingForm.expiry_date || null, notes: trainingForm.notes || null,
    });
    if (error) setError(error.message);
    else { setTrainingForm(initialTraining); setNotice("Training session added to the company training register."); await load(); }
    setBusy(false);
  }

  async function saveAttendance(ev: FormEvent) {
    ev.preventDefault(); if (!supabase) return;
    setBusy(true); setError(""); setNotice("");
    const { error } = await supabase.from("safety_training_attendance").insert({
      ...attendanceForm, company_id: companyId, attended: true,
      competency_result: attendanceForm.competency_result || null, certificate_reference: attendanceForm.certificate_reference || null,
    });
    if (error) setError(error.code === "23505" ? "Attendance has already been recorded for this employee and session." : error.message);
    else { setAttendanceForm({ ...attendanceForm, certificate_reference: "" }); setNotice("Attendance and competency result recorded."); await load(); }
    setBusy(false);
  }

  async function savePpe(ev: FormEvent) {
    ev.preventDefault(); if (!supabase) return;
    setBusy(true); setError(""); setNotice("");
    const { error } = await supabase.from("safety_ppe_issues").insert({
      ...ppeForm, company_id: companyId, quantity: Number(ppeForm.quantity),
      replacement_due: ppeForm.replacement_due || null, condition_on_issue: ppeForm.condition_on_issue || null,
      acknowledgement: ppeForm.acknowledgement || null,
    });
    if (error) setError(error.message);
    else { setPpeForm(initialPpe); setNotice("PPE issue recorded against the employee's equipment history."); await load(); }
    setBusy(false);
  }

  const employeeName = (id: string) => {
    const employee = employees.find((item) => item.id === id);
    return employee ? employee.first_name + " " + employee.last_name : "Employee record";
  };
  const trainingName = (id: string) => training.find((item) => item.id === id)?.topic || "Training session";
  const today = dateToday();
  const cutoffDate = new Date(); cutoffDate.setDate(cutoffDate.getDate() + 30);
  const cutoff = `${cutoffDate.getFullYear()}-${String(cutoffDate.getMonth()+1).padStart(2,"0")}-${String(cutoffDate.getDate()).padStart(2,"0")}`;
  const reminders = [
    ...training.filter(item=>item.expiry_date&&item.expiry_date<=cutoff).map(item=>({date:item.expiry_date!,title:"Training refresher: "+item.topic,owner:"Training register"})),
    ...ppe.filter(item=>item.replacement_due&&item.replacement_due<=cutoff).map(item=>({date:item.replacement_due!,title:"PPE replacement: "+item.item_name,owner:employeeName(item.employee_id)})),
    ...actions.filter(item=>item.status!=="Closed"&&item.due_date<=cutoff).map(item=>({date:item.due_date,title:"Corrective action: "+item.action_title,owner:item.responsible_person})),
    ...risks.filter(item=>item.status!=="Archived"&&item.review_date&&item.review_date<=cutoff).map(item=>({date:item.review_date!,title:"Risk review: "+item.activity_or_area,owner:"Risk assessment"})),
    ...employees.filter(item=>item.probation_end_date&&item.probation_end_date<=cutoff).map(item=>({date:item.probation_end_date!,title:"Probation review: "+item.first_name+" "+item.last_name,owner:"HR"})),
  ].sort((a,b)=>a.date.localeCompare(b.date));

  return <section>
    <div className="sectionhead"><div><h2>Upcoming compliance reminders</h2><span className="muted">Overdue and due-within-30-days items across training, PPE, corrective actions and HR reviews.</span></div><span className="badge">{reminders.length} reminders</span></div>
    <div className="card">{reminders.map((item,index)=><div key={item.title+index} className="toolbar" style={{justifyContent:"space-between",padding:"9px 0",borderBottom:"1px solid #e5ece4"}}><div><strong style={{fontSize:12,color:"#24382c"}}>{item.title}</strong><div className="muted">{item.owner}</div></div><span className={"badge "+(item.date<today?"red":"warn")}>{item.date<today?"Overdue":"Due "+item.date}</span></div>)}{!reminders.length&&<div className="empty">No compliance items are overdue or due in the next 30 days.</div>}</div>
    {error && <div className="notice error">{error}</div>}
    {notice && <div className="notice">{notice}</div>}

    <div className="sectionhead"><div><h2>Workplace inspection checklist</h2><span className="muted">Complete a site inspection and open a corrective action for failed checks.</span></div></div>
    <div className="card"><form onSubmit={saveInspection} className="formgrid">
      <div className="field"><label>Site / work area</label><input required value={inspectionForm.area} onChange={(e) => setInspectionForm({ ...inspectionForm, area: e.target.value })} /></div>
      <div className="field"><label>Inspector</label><input required value={inspectionForm.inspector} onChange={(e) => setInspectionForm({ ...inspectionForm, inspector: e.target.value })} /></div>
      <div className="field"><label>Inspection date</label><input type="date" required value={inspectionForm.inspection_date} onChange={(e) => setInspectionForm({ ...inspectionForm, inspection_date: e.target.value })} /></div>
      {inspectionItems.map(({ key, label }) => <div className="field" key={key}><label>{label}</label><select value={inspectionForm[key]} onChange={(e) => setInspectionForm({ ...inspectionForm, [key]: e.target.value })}><option>Compliant</option><option>Action required</option><option>Not applicable</option></select></div>)}
      <div className="field full"><label>Inspection findings and notes</label><textarea value={inspectionForm.findings} onChange={(e) => setInspectionForm({ ...inspectionForm, findings: e.target.value })} /></div>
      {inspectionItems.some(({ key }) => inspectionForm[key] === "Action required") && <>
        <div className="field full"><label>Corrective action required</label><input required value={inspectionForm.action_title} onChange={(e) => setInspectionForm({ ...inspectionForm, action_title: e.target.value })} /></div>
        <div className="field"><label>Responsible person</label><input required value={inspectionForm.responsible_person} onChange={(e) => setInspectionForm({ ...inspectionForm, responsible_person: e.target.value })} /></div>
        <div className="field"><label>Due date</label><input type="date" required value={inspectionForm.due_date} onChange={(e) => setInspectionForm({ ...inspectionForm, due_date: e.target.value })} /></div>
        <div className="field"><label>Priority</label><select value={inspectionForm.priority} onChange={(e) => setInspectionForm({ ...inspectionForm, priority: e.target.value })}>{["Low", "Medium", "High", "Critical"].map((item) => <option key={item}>{item}</option>)}</select></div>
      </>}
      <div className="field"><button className="btn" disabled={busy}>Save inspection</button></div>
    </form></div>
    <div className="card tablewrap" style={{ marginTop: 14 }}><table><thead><tr><th>Inspection</th><th>Area</th><th>Inspector</th><th>Date</th><th>Status</th></tr></thead><tbody>
      {inspections.map((item) => <tr key={item.id}><td>{item.title}</td><td>{String(item.metadata?.area || "—")}</td><td>{String(item.metadata?.inspector || "—")}</td><td>{String(item.metadata?.inspection_date || new Date(item.created_at).toLocaleDateString("en-ZA"))}</td><td><span className={"badge " + (item.status === "Open" ? "warn" : "")}>{item.status}</span></td></tr>)}
    </tbody></table>{!inspections.length && <div className="empty">No workplace inspections recorded yet.</div>}</div>

    <div className="sectionhead"><div><h2>Training register & competency</h2><span className="muted">Record safety training, attendance, certificates and refresher dates.</span></div></div>
    <div className="card"><form onSubmit={saveTraining} className="formgrid">
      <div className="field"><label>Training topic</label><input required value={trainingForm.topic} onChange={(e) => setTrainingForm({ ...trainingForm, topic: e.target.value })} placeholder="e.g. Working at heights" /></div>
      <div className="field"><label>Training provider</label><input value={trainingForm.provider} onChange={(e) => setTrainingForm({ ...trainingForm, provider: e.target.value })} /></div>
      <div className="field"><label>Trainer</label><input value={trainingForm.trainer} onChange={(e) => setTrainingForm({ ...trainingForm, trainer: e.target.value })} /></div>
      <div className="field"><label>Training date</label><input type="date" required value={trainingForm.training_date} onChange={(e) => setTrainingForm({ ...trainingForm, training_date: e.target.value })} /></div>
      <div className="field"><label>Refresher / expiry date</label><input type="date" min={trainingForm.training_date} value={trainingForm.expiry_date} onChange={(e) => setTrainingForm({ ...trainingForm, expiry_date: e.target.value })} /></div>
      <div className="field"><label>Competency assessment required</label><select value={trainingForm.competency_required ? "yes" : "no"} onChange={(e) => setTrainingForm({ ...trainingForm, competency_required: e.target.value === "yes" })}><option value="no">No</option><option value="yes">Yes</option></select></div>
      <div className="field full"><label>Notes</label><textarea value={trainingForm.notes} onChange={(e) => setTrainingForm({ ...trainingForm, notes: e.target.value })} /></div>
      <div className="field"><button className="btn" disabled={busy || !employees.length}>Add training session</button></div>
    </form></div>
    <div className="card tablewrap" style={{ marginTop: 14 }}><table><thead><tr><th>Training</th><th>Provider / trainer</th><th>Date</th><th>Refresher due</th><th>Attendance</th><th>Competency</th></tr></thead><tbody>
      {training.map((item) => { const people = attendance.filter((row) => row.session_id === item.id); return <tr key={item.id}><td><strong>{item.topic}</strong><div className="muted">{item.notes || ""}</div></td><td>{[item.provider, item.trainer].filter(Boolean).join(" · ") || "—"}</td><td>{item.training_date}</td><td>{item.expiry_date || "Not set"}</td><td>{people.length} recorded</td><td>{item.competency_required ? "Required" : "Not required"}</td></tr>; })}
    </tbody></table>{!training.length && <div className="empty">No training sessions recorded yet.</div>}</div>

    <div className="sectionhead"><div><h2>Training attendance</h2><span className="muted">Attendance is unique per employee and session.</span></div></div>
    <div className="card"><form onSubmit={saveAttendance} className="formgrid">
      <div className="field"><label>Training session</label><select required value={attendanceForm.session_id} onChange={(e) => setAttendanceForm({ ...attendanceForm, session_id: e.target.value })}><option value="">Choose session</option>{training.map((item) => <option key={item.id} value={item.id}>{item.topic} — {item.training_date}</option>)}</select></div>
      <div className="field"><label>Employee</label><select required value={attendanceForm.employee_id} onChange={(e) => setAttendanceForm({ ...attendanceForm, employee_id: e.target.value })}><option value="">Choose employee</option>{employees.map((item) => <option key={item.id} value={item.id}>{item.first_name} {item.last_name}</option>)}</select></div>
      <div className="field"><label>Competency result</label><select value={attendanceForm.competency_result} onChange={(e) => setAttendanceForm({ ...attendanceForm, competency_result: e.target.value })}><option>Competent</option><option>Not yet competent</option><option>Attendance only</option><option>Assessment pending</option></select></div>
      <div className="field"><label>Certificate reference</label><input value={attendanceForm.certificate_reference} onChange={(e) => setAttendanceForm({ ...attendanceForm, certificate_reference: e.target.value })} /></div>
      <div className="field"><button className="btn" disabled={busy || !training.length || !employees.length}>Record attendance</button></div>
    </form></div>
    <div className="card tablewrap" style={{ marginTop: 14 }}><table><thead><tr><th>Employee</th><th>Session</th><th>Result</th><th>Certificate</th></tr></thead><tbody>
      {attendance.map((item, index) => <tr key={item.session_id + item.employee_id + index}><td>{employeeName(item.employee_id)}</td><td>{trainingName(item.session_id)}</td><td>{item.competency_result || "Attendance only"}</td><td>{item.certificate_reference || "—"}</td></tr>)}
    </tbody></table>{!attendance.length && <div className="empty">No attendance has been recorded yet.</div>}</div>

    <div className="sectionhead"><div><h2>Personal protective equipment (PPE) register</h2><span className="muted">Track issue, condition, acknowledgement and replacement dates.</span></div></div>
    <div className="card"><form onSubmit={savePpe} className="formgrid">
      <div className="field"><label>Employee</label><select required value={ppeForm.employee_id} onChange={(e) => setPpeForm({ ...ppeForm, employee_id: e.target.value })}><option value="">Choose employee</option>{employees.map((item) => <option key={item.id} value={item.id}>{item.first_name} {item.last_name}</option>)}</select></div>
      <div className="field"><label>Equipment / PPE item</label><input required value={ppeForm.item_name} onChange={(e) => setPpeForm({ ...ppeForm, item_name: e.target.value })} placeholder="e.g. Safety boots" /></div>
      <div className="field"><label>Quantity</label><input type="number" min="0.01" step="0.01" required value={ppeForm.quantity} onChange={(e) => setPpeForm({ ...ppeForm, quantity: e.target.value })} /></div>
      <div className="field"><label>Issue date</label><input type="date" required value={ppeForm.issued_date} onChange={(e) => setPpeForm({ ...ppeForm, issued_date: e.target.value })} /></div>
      <div className="field"><label>Replacement due</label><input type="date" min={ppeForm.issued_date} value={ppeForm.replacement_due} onChange={(e) => setPpeForm({ ...ppeForm, replacement_due: e.target.value })} /></div>
      <div className="field"><label>Condition on issue</label><select value={ppeForm.condition_on_issue} onChange={(e) => setPpeForm({ ...ppeForm, condition_on_issue: e.target.value })}><option>New</option><option>Good</option><option>Used — inspected</option><option>Other</option></select></div>
      <div className="field full"><label>Employee acknowledgement / notes</label><textarea value={ppeForm.acknowledgement} onChange={(e) => setPpeForm({ ...ppeForm, acknowledgement: e.target.value })} /></div>
      <div className="field"><button className="btn" disabled={busy || !employees.length}>Record PPE issue</button></div>
    </form></div>
    <div className="card tablewrap" style={{ marginTop: 14 }}><table><thead><tr><th>Employee</th><th>Item</th><th>Qty</th><th>Issued</th><th>Replacement due</th><th>Status</th></tr></thead><tbody>
      {ppe.map((item) => <tr key={item.id}><td>{employeeName(item.employee_id)}</td><td>{item.item_name}</td><td>{item.quantity}</td><td>{item.issued_date}</td><td>{item.replacement_due || "Not set"}</td><td><span className={"badge " + (item.replacement_due && item.replacement_due < today ? "red" : item.replacement_due && item.replacement_due === today ? "warn" : "")}>{item.replacement_due && item.replacement_due < today ? "Overdue" : item.replacement_due && item.replacement_due === today ? "Due today" : "Issued"}</span></td></tr>)}
    </tbody></table>{!ppe.length && <div className="empty">No PPE issues recorded yet.</div>}</div>
  </section>;
}
