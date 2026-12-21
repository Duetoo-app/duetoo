package com.dutoo.dutoo

import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.widget.TextView
import androidx.recyclerview.widget.RecyclerView
import com.dutoo.dutoo.protocol.SavedHostRow
import com.google.android.material.button.MaterialButton

class SavedHostsAdapter(
    private val onReconnect: (SavedHostRow) -> Unit,
    private val onForget: (SavedHostRow) -> Unit
) : RecyclerView.Adapter<SavedHostsAdapter.Holder>() {
    private var items: List<SavedHostRow> = emptyList()

    fun submit(rows: List<SavedHostRow>) {
        items = rows
        notifyDataSetChanged()
    }

    override fun onCreateViewHolder(parent: ViewGroup, viewType: Int): Holder {
        val view = LayoutInflater.from(parent.context)
            .inflate(R.layout.item_saved_host, parent, false)
        return Holder(view)
    }

    override fun onBindViewHolder(holder: Holder, position: Int) {
        holder.bind(items[position])
    }

    override fun getItemCount(): Int = items.size

    inner class Holder(itemView: View) : RecyclerView.ViewHolder(itemView) {
        private val name = itemView.findViewById<TextView>(R.id.savedHostName)
        private val subtitle = itemView.findViewById<TextView>(R.id.savedHostSubtitle)
        private val reconnect = itemView.findViewById<MaterialButton>(R.id.savedHostReconnect)
        private val forget = itemView.findViewById<MaterialButton>(R.id.savedHostForget)

        fun bind(row: SavedHostRow) {
            name.text = row.displayName
            subtitle.text = row.subtitle
            reconnect.setOnClickListener { onReconnect(row) }
            forget.setOnClickListener { onForget(row) }
        }
    }
}
