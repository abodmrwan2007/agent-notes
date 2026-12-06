import Foundation

/// Words students write that general dictionaries often miss (medicine, biology, chemistry,
/// physics, maths). Given to Vision as custom words and used to choose between readings of
/// handwriting. Drug and anatomy names are Latin-based, so they stay as written in any language.
enum StudyVocabulary {
    static let words: [String] = """
    abdomen abduction acetylcholine acidosis actin adduction adenosine adipose adrenal adrenaline \
    aerobic afferent albumin aldosterone alkalosis allele alveoli alveolus amino amoxicillin amylase \
    anabolic anaemia anemia anaerobic analgesic anaphylaxis anatomy aneurysm angina angiotensin anion \
    anterior antibiotic antibody antigen anticoagulant antihistamine aorta aortic apoptosis appendix \
    arrhythmia arteriole artery aspirin asthma atherosclerosis atrium atrial atrophy auscultation \
    autoimmune autonomic axon bacteria bacterium basophil benign beta bicarbonate bilateral bile \
    bilirubin biopsy bradycardia bronchi bronchiole bronchitis bronchus calcitonin calcium capillary \
    carbohydrate carcinoma cardiac cardiology cardiomyopathy cartilage catabolic cation caudal cerebellum \
    cerebral cerebrum cholesterol chromosome chronic cirrhosis clavicle coagulation cochlea collagen \
    colon cornea coronary cortex cortisol cranial creatinine cyanosis cytokine cytoplasm deltoid \
    dendrite dermatology dermis diabetes diagnosis dialysis diaphragm diastole diastolic diffusion \
    distal diuretic dopamine dorsal duodenum dyspnea dyspnoea edema oedema efferent electrolyte \
    embolism embryo endocrine endocrinology endometrium endoplasmic endothelium enzyme eosinophil \
    epidermis epiglottis epinephrine epithelium erythrocyte esophagus oesophagus estrogen oestrogen \
    etiology aetiology excretion exocrine extension fascia femur fibrillation fibrin fibrinogen fibula \
    flexion follicle fracture gallbladder ganglion gastric gastrin gastritis gastroenterology gene \
    genotype gland glomerulus glucagon glucose glycogen glycolysis haemoglobin hemoglobin haemorrhage \
    hemorrhage hematology haematology hepatic hepatitis hepatocyte heterozygous histamine histology \
    homeostasis homozygous hormone humerus hydrolysis hypertension hypertrophy hypoglycemia hypotension \
    hypothalamus hypoxia ibuprofen ileum immunity immunoglobulin incision infarction inferior \
    inflammation inguinal insulin insulinoma interneuron intestine intravenous ischemia ischaemia \
    jejunum jugular keratin kidney lactate larynx lateral leukemia leukocyte ligament lipase lipid \
    lumbar lymph lymphatic lymphocyte lysosome macrophage malignant mandible medial mediastinum \
    medulla meiosis melanin membrane meninges meningitis metabolism metastasis metformin microbiology \
    mitochondria mitochondrion mitosis mitral monocyte morphine mucosa mucus muscular myelin \
    myocardial myocardium myocyte myosin necrosis neoplasm nephron nephrology neurology neuron \
    neurotransmitter neutrophil nucleotide nucleus oncology osmosis osteoblast osteoclast osteoporosis \
    ovary oxytocin pancreas pancreatic paracetamol parasympathetic parathyroid parietal pathogen \
    pathology pathophysiology pectoral pelvis penicillin pepsin pericardium peripheral peristalsis \
    peritoneum phagocytosis pharmacology pharynx phenotype phospholipid physiology pituitary placenta \
    plasma platelet pleura pneumonia posterior potassium prednisolone prognosis progesterone prolactin \
    prostate protein proximal pulmonary pylorus radius receptor rectum renal renin respiration \
    respiratory retina ribosome sacrum sagittal saliva scapula sclera secretion sepsis serotonin \
    sinoatrial sodium sphincter spleen sternum steroid stethoscope stomach subcutaneous superior \
    symptom synapse syndrome systemic systole systolic tachycardia tendon testosterone thalamus \
    thoracic thorax thrombocyte thrombosis thrombus thymus thyroid thyroxine tibia tissue trachea \
    transcription translation transverse triglyceride ulna ultrasound ureter urethra urine uterus \
    vaccine vagus valve vascular vasoconstriction vasodilation vein venous ventral ventricle \
    ventricular vertebra vertebrae vesicle villi virus vitamin warfarin \
    acetaminophen adenoma adrenocorticotropic agranulocytosis albuminuria allergen amenorrhea amiodarone \
    amlodipine anastomosis anesthesia anaesthesia angioplasty anorexia antecubital antipyretic arteriosclerosis \
    arthritis ascites aspiration atelectasis atorvastatin azotemia bacteremia bilirubinemia bisoprolol \
    bronchiectasis bronchodilator bursitis cachexia carcinogen cardiomegaly carotid catheter cellulitis \
    cephalosporin cholecystitis cholecystectomy choledocholithiasis ciprofloxacin claudication clopidogrel \
    colonoscopy colitis consolidation contraindication cyanotic cystitis defibrillation dehydration dementia \
    dermatitis diabetic diarrhea diarrhoea diclofenac digoxin diverticulitis dysphagia dysuria echocardiogram \
    eclampsia electrocardiogram embolus emphysema encephalitis encephalopathy endoscopy enteritis epilepsy \
    epistaxis erythema erythropoietin esophagitis furosemide gastroenteritis glaucoma glomerulonephritis \
    gynecology haematuria hematuria hemiplegia heparin hepatomegaly hernia hydrocephalus hyperglycemia \
    hyperkalemia hypernatremia hyperthyroidism hypokalemia hyponatremia hypothyroidism hypovolemia \
    immunodeficiency infarct intubation jaundice ketoacidosis laparoscopy laryngitis lesion leukocytosis \
    lidocaine lisinopril lymphadenopathy lymphoma melanoma metoprolol myocarditis nephrotic neuropathy \
    obstetrics omeprazole osteomyelitis osteoarthritis otitis palpation palpitation pancreatitis paralysis \
    paresthesia pathognomonic pericarditis peritonitis pharyngitis phlebitis pleural pneumothorax polyuria \
    preeclampsia prophylaxis pruritus psoriasis pulmonology pyelonephritis radiograph regurgitation \
    rheumatoid rhinitis salbutamol sarcoma schizophrenia sclerosis seizure septicemia simvastatin sinusitis \
    spirometry splenomegaly stenosis streptococcus staphylococcus syncope tamponade tetralogy thrombocytopenia \
    thyroiditis tonsillitis tuberculosis urticaria vancomycin varicella vasculitis vertigo \
    acceleration amplitude atom calculus coefficient covalent derivative electron entropy equilibrium \
    exponential frequency integral isotope logarithm molarity molecule momentum neutron oxidation \
    photosynthesis polynomial proton reduction stoichiometry titration trigonometry velocity wavelength
    """.split(separator: " ").map(String.init)

    static let lowercased: Set<String> = Set(words.map { $0.lowercased() })
}
